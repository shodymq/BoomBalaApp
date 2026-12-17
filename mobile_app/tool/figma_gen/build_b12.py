from mk import *
dk = lambda *c: {"f": [S(*c)]}
CARDD, HEADD, ACC = (34, 26, 68), (243, 238, 255), (199, 174, 255)
def story(name, x, w, grad, art, hh, ax, ay, asz, fill="FIT"):
    return [box(0, "FR", "Story / " + name, x, 108, w, 104, f=[grad], s=[S(255, 255, 255)], sw=2.5, r=22, k=1), img(1, art, ax, ay, asz, asz, hh, fill)]
nodes = [box(0, "RE", "Header", 0, 0, 390, 262, f=[PURP], r=[0, 0, 40, 40]), [0, "T", "Status time"],
         T(0, "Привет,", 20, 52, 140, 19, "Привет,", "Nunito", "SemiBold", 14, 0, "L", "H", S(255, 255, 255, 0.85)), T(0, "Гость", 20, 70, 180, 28, "Гость", "Rubik", "SemiBold", 24, 0, "L", "H", WHITE)]
nodes += story("Парк", 16, 200, ["L", [[0, 255, 154, 60, 1], [1, 217, 84, 26, 1]], [[0, 1, 0], [-1, 0, 1]]], "3d_scene_jump", "a8e0f6e0599b6d51ff58daf297b618d094b9e657", 40, -6, 120, "FILL")
nodes += story("Билеты", 224, 100, GOLD, "Image / ticket", "6150976f40f22e85cd1ef483a37cdb4a3fe75819", 10, 16, 80)
nodes += story("Праздники", 332, 100, ["L", [[0, 226, 199, 255, 1], [1, 165, 107, 255, 1]], [[0, 1, 0], [-1, 0, 1]]], "Image / cake", "52cfb34afdabb5b5f7356db1e93bc41283ea2fec", 10, 16, 80)
for name, x, blob, art, hh in [("Билеты", 16, (235, 221, 255), "Image / ticket", "6150976f40f22e85cd1ef483a37cdb4a3fe75819"), ("Праздники", 139, (255, 221, 234), "Image / cake", "52cfb34afdabb5b5f7356db1e93bc41283ea2fec"), ("Бонусы", 262, (255, 237, 179), "Image / 25_loyalty_rewards", "610f4894db36a87899f23c948f467bb5526d91c5")]:
    nodes += [box(0, "FR", "Card / " + name, x, 334, 112, 128, f=[S(255, 255, 255)], r=26, e=[["D", 42, 16, 96, 0.07, 0, 6, 18, -2]], k=1), box(1, "EL", "Blob", 40, 62, 96, 96, f=[S(*blob)]),
              img(1, art, 26, 44, 86, 86, hh, "FIT"), T(1, name, 14, 14, 100, 18, name, "Rubik", "SemiBold", 15, 0, "L", "H", INK)]
nodes += [box(0, "FR", "Action / Войти", 274, 56, 96, 44, f=[GOLD], r=16, e=[["D", 184, 106, 0, 1, 0, 4, 0, 0]], k=1), T(1, "Войти", 20.5, 11.5, 53, 20, "Войти", "Rubik", "SemiBold", 17, 0, "L", "W", ON_GOLD),
          box(0, "FR", "Card / Купить билет", 16, 232, 358, 76, f=[PURP], r=26, e=[["D", 58, 19, 128, 0.35, 0, 8, 20, -4]], k=1), T(1, "Купить билет", 24, 23.5, 162, 28, "Купить билет", "Rubik", "SemiBold", 24, 0, "L", "W", WHITE),
          img(1, "3d_ticket", 258, -2, 84, 84, "6150976f40f22e85cd1ef483a37cdb4a3fe75819"),
          T(0, "Rooms title", 20, 468, 260, 23, "Комнаты для праздника", "Rubik", "SemiBold", 19, 0, "L", "H", INK), T(0, "Rooms all", 300, 472, 70, 20, "Все ›", "Nunito", "Bold", 14, 20, "R", "H", S(72, 27, 148))]
for name, x, art, hh in [("Roblox", 16, "3d_room_blocks", "a2a86b6f54d89bc7f084660c6d99d24a9b09e4a5"), ("Ice", 138, "3d_room_ice", "881192ee32d0b8df7db416d0338481c59f71ee6d"), ("Magic", 260, "3d_room_magic", "c35dfb3d81f23913312b2f6341e5817967205663"), ("Rapunzel", 382, "3d_room_rapunzel", "511728967ce26fb71d81d96c69c25c9f173e8d4c")]:
    nodes += [box(0, "FR", "Room tile / " + name, x, 498, 112, 128, f=[S(255, 255, 255)], r=24, e=CARD_SH, k=1), img(1, art, 12, 6, 88, 88, hh), T(1, name, 0, 98, 112, 18, name, "Nunito", "Bold", 13, 18, "C", "H", INK)]
nodes += [box(0, "FR", "Quests card", 16, 634, 358, 60, f=[GOLD], r=24, e=[["D", 72, 27, 148, 0.25, 0, 8, 20, -4]], k=1), img(1, "icon3d/gift", 288, -2, 64, 64, "2cd52723d8ef5287a743849aa56ced8aa6009b6f"),
          T(1, "Первые шаги", 18, 8, 200, 24, "Первые шаги", "Rubik", "SemiBold", 18, 24, "L", "H", ON_GOLD), box(1, "RE", "Progress track", 18, 40, 150, 8, f=[S(59, 18, 128, 0.2)], r=4), box(1, "RE", "Progress fill", 18, 40, 38, 8, f=[S(90, 31, 200)], r=4),
          T(1, "1 из 4", 178, 34, 80, 18, "1 из 4", "Nunito", "Bold", 13, 18, "L", "H", ON_GOLD),
          box(0, "RE", "Booking bar", 0, 700, 390, 90, f=[S(245, 138, 46)], r=[26, 26, 0, 0]), T(0, "Продолжить бронирование", 20, 714, 280, 19, "Продолжить бронирование", "Rubik", "Medium", 16, 0, "L", "H", WHITE),
          T(0, "›", 350, 706, 20, 33, "›", "Rubik", "SemiBold", 28, 0, "C", "H", WHITE), [0, "FR", "Navigation"], [0, "EL", "QR button"], [0, "FR", "Home indicator"], [0, "RE", "QR cell"], [0, "RE", "QR cell"], [0, "RE", "QR cell"], [0, "RE", "QR cell"]]
kk = {"1": "Сәлем,", "2": "Қонақ", "3": "Билеттер", "4": "Мерекелер", "5": "Бонустар", "6": "Кіру", "7": "Билет алу", "8": "Мереке бөлмелері", "9": "Барлығы ›", "14": "Алғашқы қадамдар", "15": "1 / 4", "16": "Брондауды жалғастыру"}
dark = {"2": dk(255, 255, 255), "10": dk(*CARDD), "13": dk(*HEADD), "14": dk(*CARDD), "17": dk(*HEADD), "18": dk(*CARDD), "21": dk(*HEADD), "27": dk(*HEADD), "28": dk(*ACC), "29": dk(*CARDD), "31": dk(*HEADD), "32": dk(*CARDD), "34": dk(*HEADD), "35": dk(*CARDD),
        "37": dk(*HEADD), "38": dk(*CARDD), "40": dk(*HEADD), "45": dk(106, 53, 200), **dk_root()}
save("guesthome", screen("57:54", "guest / Главная гостя", nodes, kk, dark))
