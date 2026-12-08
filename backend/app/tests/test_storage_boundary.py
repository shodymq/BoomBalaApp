"""F-04 regression proof: storage deletion cannot leave the media root.

Every test plants a sentinel file *outside* the media root (or in another
user's namespace) and proves that no storage call site can delete or write it.
"""

from __future__ import annotations

import os
from pathlib import Path
import tempfile
from types import SimpleNamespace
import unittest
from uuid import uuid4

from pydantic import ValidationError

from app.core.config.settings import Settings
from app.core.storage.backend import LocalStorageBackend, S3StorageBackend
from app.modules.admin_news.schemas import AdminNewsCreateRequest, AdminNewsUpdateRequest
from app.modules.admin_news.service import AdminNewsService
from app.modules.mobile_profile.service import MobileProfileService

TRAVERSAL_KEYS = (
    '../sentinel.txt',
    '../../sentinel.txt',
    'news/../../sentinel.txt',
    'avatars/../../sentinel.txt',
    './../sentinel.txt',
    '..\\sentinel.txt',
    'news/%2e%2e/sentinel.txt',
    'news/x.jpg\x00.txt',
    '',
    '.',
    'news//x.jpg',
)


class _Workspace:
    """tmp/ ├── media/ (root) └── sentinel.txt (must survive)"""

    def __init__(self) -> None:
        self._tmp = tempfile.TemporaryDirectory()
        base = Path(self._tmp.name)
        self.root = base / 'media'
        self.root.mkdir()
        self.sentinel = base / 'sentinel.txt'
        self.sentinel.write_text('journal')
        self.outside_dir = base / 'outside'
        self.outside_dir.mkdir()

    def cleanup(self) -> None:
        self._tmp.cleanup()


class LocalStorageBoundaryTests(unittest.TestCase):
    def setUp(self) -> None:
        self.ws = _Workspace()
        self.storage = LocalStorageBackend(
            media_root=str(self.ws.root),
            public_base_url='https://api.test',
            media_url_prefix='/media',
        )

    def tearDown(self) -> None:
        self.ws.cleanup()

    def test_delete_rejects_traversal_keys(self) -> None:
        for key in TRAVERSAL_KEYS:
            with self.subTest(key=key):
                try:
                    self.storage.delete(key)
                except ValueError:
                    pass
                self.assertTrue(self.ws.sentinel.exists(), f'{key!r} deleted a file outside root')

    def test_delete_rejects_absolute_key(self) -> None:
        try:
            self.storage.delete(str(self.ws.sentinel))
        except ValueError:
            pass
        self.assertTrue(self.ws.sentinel.exists())

    def test_save_rejects_traversal_and_absolute_keys(self) -> None:
        target = self.ws.root.parent / 'planted.jpg'
        for key in ('../planted.jpg', str(target), 'news/../../planted.jpg'):
            with self.subTest(key=key):
                with self.assertRaises(ValueError):
                    self.storage.save(b'x', key, 'image/jpeg')
                self.assertFalse(target.exists())

    def test_symlinked_directory_cannot_escape_root(self) -> None:
        (self.ws.root / 'news').symlink_to(self.ws.outside_dir, target_is_directory=True)
        victim = self.ws.outside_dir / f'{uuid4().hex}.jpg'
        victim.write_bytes(b'outside')
        with self.assertRaises(ValueError):
            self.storage.save(b'x', f'news/{uuid4().hex}.jpg', 'image/jpeg')
        try:
            self.storage.delete(f'news/{victim.name}')
        except ValueError:
            pass
        self.assertTrue(victim.exists(), 'delete followed a symlink out of the media root')
        self.assertEqual(len(list(self.ws.outside_dir.iterdir())), 1)

    def test_symlinked_file_target_survives(self) -> None:
        (self.ws.root / 'news').mkdir()
        link = self.ws.root / 'news' / f'{uuid4().hex}.jpg'
        link.symlink_to(self.ws.sentinel)
        try:
            self.storage.delete(f'news/{link.name}')
        except ValueError:
            pass
        self.assertTrue(self.ws.sentinel.exists())
        self.assertEqual(self.ws.sentinel.read_text(), 'journal')

    def test_valid_key_round_trip_still_works(self) -> None:
        key = f'news/{uuid4().hex}.jpg'
        stored = self.storage.save(b'img', key, 'image/jpeg')
        self.assertEqual(stored.url, f'https://api.test/media/{key}')
        self.assertTrue((self.ws.root / key).exists())
        self.storage.delete(key)
        self.assertFalse((self.ws.root / key).exists())
        self.storage.delete(key)  # idempotent


class _FakeS3Client:
    def __init__(self) -> None:
        self.deleted: list[str] = []
        self.put: list[str] = []

    def delete_object(self, *, Bucket: str, Key: str) -> None:
        self.deleted.append(Key)

    def put_object(self, *, Bucket: str, Key: str, Body: bytes, ContentType: str) -> None:
        self.put.append(Key)


class S3StorageBoundaryTests(unittest.TestCase):
    def test_s3_rejects_unsafe_keys(self) -> None:
        storage = S3StorageBackend(bucket='b')
        client = _FakeS3Client()
        storage._client = client
        for key in TRAVERSAL_KEYS + ('/news/x.jpg',):
            with self.subTest(key=key):
                with self.assertRaises(ValueError):
                    storage.delete(key)
                with self.assertRaises(ValueError):
                    storage.save(b'x', key, 'image/jpeg')
        self.assertEqual(client.deleted, [])
        self.assertEqual(client.put, [])


class _NewsRepo:
    def __init__(self, item) -> None:
        self.item = item
        self.deleted = False

    def get_by_id(self, news_id: str):
        return self.item if news_id == self.item.id else None

    def delete(self, item) -> None:
        self.deleted = True


class _NotificationRepo:
    def delete_by_news_id(self, news_id: str) -> None:
        return None


class AdminNewsStorageBoundaryTests(unittest.TestCase):
    MALICIOUS_URLS = (
        '/media/../../sentinel.txt',
        '/media/news/../../sentinel.txt',
        'https://api.test/media/../../sentinel.txt',
        'https://evil.example/media/../../sentinel.txt',
        '/media/avatars/abc/def.jpg',
        '/media/news/../avatars/u/x.jpg',
    )

    def setUp(self) -> None:
        self.ws = _Workspace()
        self.settings = Settings(
            app_env='test',
            storage_backend='local',
            media_root=str(self.ws.root),
            media_url_prefix='/media',
            public_base_url='https://api.test',
        )
        self.storage = LocalStorageBackend(
            media_root=str(self.ws.root),
            public_base_url='https://api.test',
            media_url_prefix='/media',
        )

    def tearDown(self) -> None:
        self.ws.cleanup()

    def test_schema_rejects_media_paths_outside_news_namespace(self) -> None:
        for url in self.MALICIOUS_URLS[:2] + self.MALICIOUS_URLS[4:]:
            with self.subTest(url=url):
                with self.assertRaises(ValidationError):
                    AdminNewsCreateRequest(title='Новость', image_url=url, description='Текст')
                with self.assertRaises(ValidationError):
                    AdminNewsUpdateRequest(image_url=url)

    def test_schema_accepts_uploaded_news_image(self) -> None:
        key = f'news/{uuid4().hex}.webp'
        for url in (f'/media/{key}', f'https://api.test/media/{key}', 'https://cdn.example/a.jpg'):
            AdminNewsCreateRequest(title='Новость', image_url=url, description='Текст')

    def test_delete_news_never_deletes_outside_news_namespace(self) -> None:
        avatar_dir = self.ws.root / 'avatars' / 'abc'
        avatar_dir.mkdir(parents=True)
        avatar = avatar_dir / 'def.jpg'
        avatar.write_bytes(b'avatar')
        for url in self.MALICIOUS_URLS:
            with self.subTest(url=url):
                item = SimpleNamespace(id=uuid4().hex, image_url=url)
                repo = _NewsRepo(item)
                service = AdminNewsService(
                    repository=repo,
                    notification_repository=_NotificationRepo(),
                    event_repository=SimpleNamespace(),
                    storage=self.storage,
                    settings=self.settings,
                )
                service.delete_news(item.id)
                self.assertTrue(repo.deleted)
                self.assertTrue(self.ws.sentinel.exists(), f'{url} deleted outside root')
                self.assertTrue(avatar.exists(), f'{url} deleted a user avatar')

    def test_delete_news_removes_its_own_uploaded_image(self) -> None:
        key = f'news/{uuid4().hex}.jpg'
        self.storage.save(b'img', key, 'image/jpeg')
        item = SimpleNamespace(id=uuid4().hex, image_url=f'https://api.test/media/{key}')
        service = AdminNewsService(
            repository=_NewsRepo(item),
            notification_repository=_NotificationRepo(),
            event_repository=SimpleNamespace(),
            storage=self.storage,
            settings=self.settings,
        )
        service.delete_news(item.id)
        self.assertFalse((self.ws.root / key).exists())


class _UserRepo:
    def __init__(self) -> None:
        self.db = SimpleNamespace(rollback=lambda: None)

    def update(self, user, **kwargs):
        for key, value in kwargs.items():
            setattr(user, key, value)
        return user


class AvatarStorageBoundaryTests(unittest.TestCase):
    def setUp(self) -> None:
        self.ws = _Workspace()
        self.settings = Settings(
            app_env='test',
            storage_backend='local',
            media_root=str(self.ws.root),
            media_url_prefix='/media',
            public_base_url='https://api.test',
            ticket_qr_secret='q' * 48,
        )
        self.storage = LocalStorageBackend(
            media_root=str(self.ws.root),
            public_base_url='https://api.test',
            media_url_prefix='/media',
        )
        self.service = MobileProfileService(
            user_repository=_UserRepo(),
            request_history_repository=SimpleNamespace(),
            storage=self.storage,
            settings=self.settings,
        )

    def tearDown(self) -> None:
        self.ws.cleanup()

    def _user(self, avatar_url: str | None):
        return SimpleNamespace(
            id=uuid4().hex,
            avatar_url=avatar_url,
            phone=None,
            email=None,
            first_name=None,
            last_name=None,
            onboarding_completed_at=None,
            privacy_consent_at=None,
            privacy_consent_version=None,
        )

    def test_delete_avatar_never_touches_other_users_or_outside_root(self) -> None:
        other_id = uuid4().hex
        other_key = f'avatars/{other_id}/{uuid4().hex}.jpg'
        self.storage.save(b'other', other_key, 'image/jpeg')
        for url in (
            'https://api.test/media/../../sentinel.txt',
            'https://img.clerk.example/media/../../sentinel.txt',
            f'https://api.test/media/{other_key}',
            f'https://evil.example/x/media/{other_key}',
        ):
            with self.subTest(url=url):
                user = self._user(url)
                self.service.delete_avatar(user)
                self.assertIsNone(user.avatar_url)
                self.assertTrue(self.ws.sentinel.exists())
                self.assertTrue((self.ws.root / other_key).exists(), 'deleted another user avatar')

    def test_delete_avatar_removes_own_file(self) -> None:
        user = self._user(None)
        key = f'avatars/{user.id}/{uuid4().hex}.png'
        self.storage.save(b'mine', key, 'image/png')
        user.avatar_url = f'https://api.test/media/{key}'
        self.service.delete_avatar(user)
        self.assertFalse((self.ws.root / key).exists())


if __name__ == '__main__':
    unittest.main()
