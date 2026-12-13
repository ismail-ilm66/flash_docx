# Flash Dox site

Static pages the app and the Play listing link to: `index.html` (home),
`privacy.html` (privacy policy) and `faq.html`. No build step; shared
styles in `style.css`, Manrope from `fonts/`, icon from the Android
launcher icon.

Published with Firebase Hosting (project `flashdox`, site `flashdox`;
config in the repo's `firebase.json`):

- Home: https://flashdox.web.app/
- Privacy policy: https://flashdox.web.app/privacy.html
- FAQ: https://flashdox.web.app/faq.html
- AdMob: https://flashdox.web.app/app-ads.txt

`lib/core/constants/app_info.dart` (`siteUrl`) points the app's Settings
links here; the privacy URL also goes in Play Console, and the Play
listing's developer website is `https://flashdox.web.app` so AdMob finds
`app-ads.txt` at its root.

To update: edit the files here, then run `firebase deploy --only hosting`
from the repo root. When the privacy policy changes, update "Last updated".

Versions up to 1.0.2 link to the old GitHub Pages copy
(`ismail-ilm66/flash-dox-site`); keep it online, pointing to this site.
