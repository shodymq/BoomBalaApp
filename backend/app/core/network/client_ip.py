"""Client address resolution behind the reverse proxy (F-05).

Production/staging run Caddy on the same host: every public request reaches
FastAPI from 127.0.0.1 with ``X-Forwarded-For`` set by Caddy. The immediate
peer is therefore never the client, and must not be used for allowlists or
per-client rate limits.
"""

from __future__ import annotations

from ipaddress import IPv4Address, IPv6Address, ip_address

from fastapi import Request

from ..config.settings import Settings, get_settings

_FORWARDING_HEADERS = ('x-forwarded-for', 'forwarded', 'x-real-ip')


def _parse(value: str | None) -> IPv4Address | IPv6Address | None:
    try:
        return ip_address((value or '').strip())
    except ValueError:
        return None


def _peer(request: Request) -> str:
    return request.client.host if request.client is not None else ''


def client_ip(request: Request, settings: Settings | None = None) -> str:
    """Best-effort client IP for rate-limit keys (never trusted for access)."""
    from ...modules.auth_security.dependencies import resolve_client_ip

    settings = settings or get_settings()
    return resolve_client_ip(
        immediate_peer=_peer(request),
        forwarded_for=request.headers.get('x-forwarded-for'),
        trusted_proxy_networks=settings.trusted_proxy_networks,
    )


def service_source_ip(request: Request, settings: Settings | None = None) -> str | None:
    """Source address for IP allowlists of internal service endpoints.

    Fail-closed rules:
    * no forwarding header: the TCP peer is the caller (direct loopback call);
    * forwarding header from a peer that is neither trusted nor loopback: the
      header is attacker data, the peer is the caller;
    * forwarding header from a trusted proxy: the rightmost address that is
      not itself a trusted proxy is the caller; if there is none (spoofed
      ``127.0.0.1``, garbage) the source is unknown -> ``None``;
    * forwarding header from an untrusted loopback peer (a local proxy that is
      not declared in TRUSTED_PROXY_CIDRS): unknown -> ``None``.
    """
    settings = settings or get_settings()
    peer_text = _peer(request).strip()
    peer = _parse(peer_text)
    if peer is None:
        return None
    forwarded = any(request.headers.get(name) for name in _FORWARDING_HEADERS)
    if not forwarded:
        return str(peer)
    trusted = settings.trusted_proxy_networks
    peer_trusted = any(peer in network for network in trusted)
    if not peer_trusted:
        return None if peer.is_loopback else str(peer)
    for candidate_text in reversed((request.headers.get('x-forwarded-for') or '').split(',')):
        candidate = _parse(candidate_text)
        if candidate is None:
            return None
        if any(candidate in network for network in trusted):
            continue
        return str(candidate)
    return None
