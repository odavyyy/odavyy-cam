<p align="center">
  <img src="docs/banner.en.png" alt="oDavyy Cam: your Wi-Fi camera, no cloud" width="100%">
</p>

# oDavyy Cam

[Português](README.md) · **English**

<p align="center">
  <a href="https://github.com/odavyyy/odavyy-cam/releases/latest/download/oDavyyCam-arm64.apk"><img src="docs/botoes/android.en.svg" alt="Download the Android APK (v1.2.1)" width="330"></a>
  &nbsp;&nbsp;
  <a href="https://github.com/odavyyy/odavyy-cam/releases/latest/download/oDavyyCam-Setup.exe"><img src="docs/botoes/windows.en.svg" alt="Download for Windows (v1.2.1)" width="330"></a>
</p>

<p align="center">
  Android 7+ (<a href="https://github.com/odavyyy/odavyy-cam/releases/latest/download/oDavyyCam-32bits.apk">32-bit phones</a>) · 64-bit Windows 10 or 11 (tested on 11) · unsigned ·
  <a href="https://github.com/odavyyy/odavyy-cam/releases/latest/download/oDavyyCam-Windows.zip">portable version (.zip)</a> ·
  <a href="https://github.com/odavyyy/odavyy-cam/releases/latest/download/oDavyyCam-servidor.zip">recording server</a> · <a href="https://github.com/odavyyy/odavyy-cam/releases/latest">all versions</a>
</p>

oDavyy Cam shows XiongMai Wi-Fi cameras (the ones that use the iCSee app) straight over your home network,
with no account, no cloud and no ads. Created by [odavyyy](https://github.com/odavyyy).

> **The app interface is in Portuguese.**

## Features

- Live HD or SD video, full screen and zoom
- Single-lens and multi-lens devices
- Pan and tilt, with 6 saved positions that have a name and a photo
- Snapshots and recording on the phone or PC
- Turns SD card recording on and off
- Continuous recording on your own server (Windows, Linux or Termux), found automatically on your Wi-Fi, with HD or low-bitrate recording and playback by day inside the app
- **Motion only:** your server marks when something moved, and the player skips the still parts. It compares images on your own computer; it does not recognise people
- **Save a piece:** pick a start and an end and keep just that part, without re-encoding
- In-app updates, only when you ask, verified with SHA-256

- **Talk, siren and light** (when the camera supports them): hold to talk, manual alarm, one tap white light and infrared, restoring the previous setting when turned off.
- **Auto return and patrol:** go back to a saved position when idle, look at another one every so often, or cycle through them at night. Only while the app is open.

Talk, siren, light and patrol have not been tested on a real camera yet.

## Screens

| Live view | Saved positions |
|---|---|
| <img src="docs/celular.png" alt="Live view on the phone" width="300"> | <img src="docs/celular_posicoes.png" alt="Saved positions" width="300"> |

![The Windows app](docs/pc.jpg)

Screenshots were taken in demo mode, with public domain (CC0) photos from Wikimedia Commons instead of camera feeds.

## Tested

Only one camera model (XiongMai X3-WE2Q), on Windows 11 and a Galaxy A9 (Android 8). Real-camera tests ran on the PC.
Motion detection, thumbnails, clips, the new recordings screen and H.264 lenses were tested only with synthetic video and a simulated camera.
With motion detection on, the server also rewrites each finished file once (no re-encoding, checked before replacing) so seeking is instant.
The Portuguese page lists what was and was not tested.

## Credits and license

Created and maintained by odavyyy, developed with the help of [Claude](https://www.anthropic.com/claude) (Anthropic).
[MIT](LICENSE) license. Independent project, not affiliated with XiongMai or iCSee.
