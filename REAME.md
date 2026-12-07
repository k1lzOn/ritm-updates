# Ritm Updates

Android-релизы Ritm.

## Ritm 3.9.10

- Версия: `3.9.10`
- versionCode: `31`
- Скачать: [Ritm.apk](https://raw.githubusercontent.com/k1lzOn/ritm-updates/main/releases/3.9.10/Ritm.apk)
- Страница релиза: https://github.com/k1lzOn/ritm-updates/releases/tag/v3.9.10
- SHA-256: `b8a58a67431cd4ad1d24cff633aede25717c92b8fa9d98c51393922f2ef44bbb`

### Что нового

- Нижняя навигация оформлена в стиле капсулы.
- Убран светящийся внешний контур у нижней панели.
- Обновлены номер версии и информация о сборке до `3.9.10`.

Все релизы: https://github.com/k1lzOn/ritm-updates/releases

## Исходный код Ritm 3.9.13

Сохранён исходный проект WebView-приложения:

- `ritm/index.html` — основной интерфейс и логика приложения;
- `android/app/src/main/` — Android WebView-оболочка и ресурсы;
- `tests/` — проверки исходного JavaScript и пути отправки текста.

`ritm/index.html` — канонический web-ресурс. При сборке `android/build.sh` копирует его в Android assets. Требуются Android SDK platform 35, build-tools 35.0.0 и JDK 17+ (`ANDROID_HOME` должен указывать на SDK).

Проверки, доступные без Android SDK:

```sh
node tests/test-chat-input.js
python tests/check-web-syntax.py
python -m py_compile tests/test-interval.py
```

`tests/test-interval.py` дополнительно требует Playwright и Chromium. APK можно собрать локально через `bash android/build.sh` при наличии указанных SDK/JDK либо запустить workflow `Build Ritm Android APK` через GitHub Actions. CI-сборка использует временный debug-ключ; чтобы поставить её поверх прежней версии, нужен исходный ключ подписи, которого нет в исходном архиве. Без него потребуется удалить установленную версию перед установкой тестового APK.
