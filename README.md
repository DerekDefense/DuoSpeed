# DuoSpeed

Measures how much UDP a Wi-Fi link carries between a Linux PC and an iPhone or iPad. It shares no code with [DuoLight](https://github.com/DerekDefense/DuoLight).

## Install

Paste `https://github.com/DerekDefense/DuoSpeed` into [DuoLoader](https://github.com/DerekDefense/DuoLoader) on your Mac, choose your device and press Install.

## Start the sender

On the PC (Python 3, no root):

```bash
curl -sL https://raw.githubusercontent.com/DerekDefense/DuoSpeed/main/duospeed.py | python3 -
```

It prints the PC's addresses. It uses UDP and TCP port 48123 and answers only addresses on the local network. Press Ctrl-C when done.

## Run a test and read the results

Open DuoSpeed on the device, enter one of the addresses and tap **Run Test**. It takes about two minutes, the last one a long run at the best rate. The screen says which rate the network carried and where to look next. **Share Report** gives the full figures.

A rate that passes shows what the network carries with this test. It doesn't prove that another app receives, decodes and paces its packets in time.

## Build

Open `DuoSpeed.xcodeproj` in Xcode 27.1, choose your own team under Signing and run it on your device.

## More

[Verifying a release](docs/security.md#verifying-a-release) · [Changelog](CHANGELOG.md) · [GPL-3.0](LICENSE)
