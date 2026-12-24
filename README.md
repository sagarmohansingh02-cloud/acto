<p align="center"><img src="docs/icon.png" width="128" alt="Acto icon"></p>

# Acto

A menu bar monitor for the Mac that also keeps your fans running.

Acto shows CPU, GPU, memory, temperatures and other sensors, and lets you control the fans. It is a modified version of [Stats](https://github.com/exelban/stats) by Serhiy Mytrovtsiy.

<p align="center">
  <img src="docs/sensors-dark.png" width="300" alt="Sensors panel in dark mode">
  <img src="docs/sensors-light.png" width="300" alt="Sensors panel in light mode">
</p>

## Fan modes

| Mode | What it does |
|---|---|
| Automatic | Never stops. Minimum speed up to 55°C, full speed at 90°C |
| Manual | Holds the speed you choose for each fan. Goes to full speed above 98°C until the Mac cools |
| Full Frost | Maximum speed |

A small helper runs in the background and holds the fans, so they keep going when Acto is closed. It gives them back to macOS when the Mac sleeps, when the helper stops, or when it cannot read a temperature.

## Build and install

You need an Apple silicon Mac with fans, macOS 14 or later, and Xcode. Acto has been tested on one Mac so far, a MacBook Pro with M5 Pro.

```bash
git clone https://github.com/sagarmohansingh02-cloud/acto.git
cd acto
scripts/build.sh
cp -R build/Acto.app /Applications/
open /Applications/Acto.app
```

Click the temperature in the menu bar, then **Set Up Fan Control**. macOS asks for your password once, because only an administrator can control the fans.

To remove the helper, open Acto's settings and click **Uninstall** next to the fan helper.

## Differences from Stats

- Its own fan helper with the three modes above. There is no way to switch the fans off.
- Redesigned panels and settings sidebar.
- No remote monitoring account, no self-update and no donation reminders. Nothing about your Mac is sent to a Stats server, except that the optional Network module asks `ip.mac-stats.com` for your public IP address. To support the original author, visit [Stats](https://github.com/exelban/stats).
- No desktop widgets, which need an Apple developer certificate.

## Folders

- `Monitor`: the app, based on Stats 3.1.5
- `Helper`: the background fan helper
- `tests`: checks for the fan logic

`Acto.app/Contents/MacOS/Acto --snapshot <folder>` saves a picture of every enabled panel without showing a window.

## Safety

Changing fan speeds is at your own risk.

## License

MIT. See [LICENSE](LICENSE).
