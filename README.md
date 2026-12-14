# Ledger iOS

Автономное iOS-приложение для учёта личных финансов на SwiftUI + WKWebView с поддержкой **OTA-обновлений** через GitHub Pages и автоматической сборкой IPA через GitHub Actions.

## Возможности и защита OTA-обновлений

- **Мгновенные Web-OTA обновления без переустановки IPA:** при изменении HTML/CSS/JS и пуше в `main` GitHub Actions генерирует `manifest.json` с SHA-256 хешами и версионными путями `files/<version>/` (защита от рассинхрона кэша CDN) и публикует их в ветку `ota` (`https://raw.githubusercontent.com/minosssh1/Ledger-ios/ota/manifest.json`).
- **Целостность и атомарность:** каждый файл проверяется по SHA-256 в `staging/`, затем атомарно переносится в `versions/<version>/`.
- **Защита данных (`localStorage` + нативный бэкап):** WebView работает на кастомной схеме `ledger://app/` (единый origin для встроенного бандла и OTA-версий), а все данные дополнительно атомарно сохраняются в `Application Support/LedgerData/ledger-data.json` (с резервной копией `.bak.json`).
- **Watchdog и автооткат:** при первом запуске новой OTA-версии включается 6-секундный watchdog. Если страница не подтвердила готовность (`ready`), упала с ошибкой JS или крашнулась — приложение автоматически откатывается на предыдущую рабочую версию и добавляет битую версию в чёрный список.
- **Проверка совместимости (`minAppVersion`):** если обновление требует новой нативной сборки Swift, приложение не ставит несовместимый веб-бандл, а предлагает открыть новый релиз IPA.
- **Источник для Feather / AltStore:** `https://raw.githubusercontent.com/minosssh1/Ledger-ios/ota/apps.json` автоматически обновляется при публикации релиза с тегом `v*`.

## Как выпустить обновление

### 1. Веб-обновление по OTA (HTML/CSS/JS — без переустановки IPA)
1. Внеси правки в `LedgerIOS/Resources/` (`index.html`, `style.css`, `app.js`).
2. Увеличь `"version"` в `LedgerIOS/Resources/web-version.json` (например, `1.0.2` → `1.0.3`).
3. Сделай `git push origin main` — GitHub Actions автоматически задеплоит обновление на GitHub Pages.
4. Приложение на iPhone само обнаружит обновление при открытии (или по кнопке «Проверить обновления» внизу экрана).

### 2. Нативное обновление IPA (если менялся Swift-код)
1. Обнови `CFBundleShortVersionString` и `CFBundleVersion` в `LedgerIOS/Info.plist` и `minAppVersion` в `LedgerIOS/Resources/web-version.json`.
2. Создай и запушь тег: `git tag v1.0.3 && git push origin v1.0.3`.
3. GitHub Actions соберёт `Ledger-unsigned.ipa`, прикрепит его к GitHub Release и обновит `apps.json`.

## Локальная сборка на Mac

```bash
chmod +x scripts/build-unsigned-ipa.sh
./scripts/build-unsigned-ipa.sh
```

Готовый файл: `build/Ledger-unsigned.ipa` (Bundle ID: `com.ledger.personal`). Импортируй его в Feather и подпиши своим сертификатом и provisioning profile.
