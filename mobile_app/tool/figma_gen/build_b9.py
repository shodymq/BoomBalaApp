from mk import *
dk = lambda *c: {"f": [S(*c)]}
GLOW = S(255, 241, 191); GLOW2 = S(241, 234, 255)
def perm(fid, name, art, ah, gy, ay, asz, title, ty, items=(), body=None, btn=("", 0, 0), btn_y=690, later=None, kk=None, dark=None):
    nodes = [[0, "T", "Status time"], box(0, "EL", "Glow", 45, gy, 300, 300, f=[GLOW if gy == 70 or fid == "137:278" and False else GLOW]), img(0, art, 70 if asz == 250 else 95, ay, asz, asz, ah), T(0, title, 24, ty, 342, 34, title, "Rubik", "SemiBold", 28, 34, "C", "H", HEAD)]
    return nodes
def screenp(fid, name, glow, glow_y, art, ah, art_x, art_y, art_s, title, title_y, title_sz, title_lh, title_h, body, btn, btn_lx, btn_lw, extra=(), kk=None, dark=None):
    nodes = [[0, "T", "Status time"], box(0, "EL", "Glow", 45, glow_y, 300, 300, f=[glow]), img(0, art, art_x, art_y, art_s, art_s, ah),
             T(0, title, 24, title_y, 342, title_h, title, "Rubik", "SemiBold", title_sz, title_lh, "C", "H", HEAD)]
    nodes += list(extra)
    if body: nodes.append(body)
    nodes += action(btn, 690, btn_lx, btn_lw)
    return nodes
# 135:279
ex = []
for i, t in enumerate(["Статус заявки на праздник", "Напоминания о визите", "Акции и скидки"]):
    ex += [box(0, "EL", "Check", 48, 466 + 44 * i, 26, 26, f=[PURP]), T(0, "✓", 48, 470 + 44 * i, 26, 18, "✓", "Nunito", "Bold", 13, 18, "C", "H", WHITE),
           T(0, t, 86, 468 + 44 * i, 270, 20, t, "Nunito", "Bold", 14, 20, "L", "H", INK)]
nodes = screenp("135:279", "permNotif", GLOW, 70, "icon3d/bell", "c521b3bb714584ccf54ee6fc6439fcf7f1af0af7", 70, 90, 250, "Не пропустите главное", 370, 28, 34, 34, None, "Разрешить уведомления", 58, 226, ex)
nodes.append(T(0, "Не сейчас", 24, 764, 342, 20, "Не сейчас", "Nunito", "Bold", 14, 20, "C", "H", S(72, 27, 148)))
save("permnotif", screen("135:279", "permNotif / Разрешить уведомления", nodes, {"1": "Маңыздысын жіберіп алмаңыз", "3": "Мерекеге өтінім күйі", "5": "Келу туралы еске салу", "7": "Акциялар мен жеңілдіктер", "8": "Хабарландыруға рұқсат беру", "9": "Қазір емес"},
     {"1": dk(74, 58, 16), "3": dk(233, 225, 255), "6": dk(243, 238, 255), "9": dk(243, 238, 255), "12": dk(243, 238, 255), "15": dk(199, 174, 255), **dk_root()}))
# 135:302
nodes = [[0, "T", "Status time"], box(0, "EL", "Glow", 45, 70, 300, 300, f=[GLOW]), img(0, "icon3d/map_tile", 70, 90, 250, 250, "25189950edbaa4fe3e795148759c7b177f45f37d"),
         T(0, "Покажем парк рядом", 24, 370, 342, 34, "Покажем парк рядом", "Rubik", "SemiBold", 28, 34, "C", "H", HEAD)] + action("Разрешить геолокацию", 690, 64, 214) + [
         T(0, "Геолокация нужна только для маршрута и подсказок по пути.", 40, 450, 310, 48, "Геолокация нужна только для маршрута и подсказок по пути.", "Nunito", "Medium", 16, 24, "C", "H", MUTED),
         T(0, "Не сейчас", 24, 764, 342, 20, "Не сейчас", "Nunito", "Bold", 14, 20, "C", "H", S(72, 27, 148))]
save("permlocation", screen("135:302", "permLocation / Геолокация", nodes, {"1": "Жақын паркті көрсетеміз", "2": "Геолокацияға рұқсат беру", "3": "Геолокация тек маршрут пен жол бойындағы кеңестер үшін қажет.", "4": "Қазір емес"},
     {"1": dk(74, 58, 16), "3": dk(233, 225, 255), "6": dk(183, 173, 214), "7": dk(199, 174, 255), **dk_root()}))
# system pages
def sysp(slug, fid, name, art, ah, gy, ay, title, ty, tsz, tlh, th, body, by, bh, bx, bw, btn, blx, blw, kk, bodyfirst=False):
    nodes = [[0, "T", "Status time"], box(0, "EL", "Glow", 45, gy, 300, 300, f=[GLOW2]), img(0, art, 95, ay, 200, 200, ah),
             T(0, title, 24, ty, 342, th, title, "Rubik", "SemiBold", tsz, tlh, "C", "H", HEAD),
             T(0, body, bx, by, bw, bh, body, "Nunito", "Medium", 16, 24, "C", "H", MUTED)] + action(btn, 690, blx, blw)
    save(slug, screen(fid, name, nodes, kk, {"1": dk(46, 35, 88), "3": dk(233, 225, 255), "4": dk(183, 173, 214), **dk_root()}))
sysp("sessionexpired", "135:315", "sessionExpired / Сессия истекла", "icon3d/lock", "f66f25dfd3d65f5e892cdc4a984d37dd329ac8fd", 130, 150, "Сессия истекла", 390, 28, 34, 34, "Войдите снова, чтобы продолжить.", 438, 24, 24, 342, "Войти снова", 114, 114,
     {"1": "Сессия аяқталды", "2": "Жалғастыру үшін қайта кіріңіз.", "3": "Қайта кіру"})
sysp("forceupdate", "137:278", "forceUpdate / Обновите приложение", "3d_update", "d8835f3b7bc48997c2de00e0861b26f30d89fd11", 110, 130, "Нужно обновить приложение", 370, 24, 30, 60, "Мы добавили важные улучшения. Обновите приложение, чтобы продолжить.", 442, 72, 32, 326, "Обновить", 127, 88,
     {"1": "Қосымшаны жаңарту керек", "2": "Маңызды жақсартулар қосылды. Жалғастыру үшін қосымшаны жаңартыңыз.", "3": "Жаңарту"})
sysp("maintenance", "137:290", "maintenance / Технические работы", "3d_tools", "ce72e9ea0989a3143f503f83ed67914713f4ec0e", 110, 130, "Технические работы", 370, 24, 30, 30, "Скоро всё заработает. Попробуйте позже.", 412, 24, 32, 326, "Повторить", 122, 98,
     {"1": "Техникалық жұмыстар", "2": "Жақында бәрі жұмыс істейді. Кейінірек қайталап көріңіз.", "3": "Қайталау"})
