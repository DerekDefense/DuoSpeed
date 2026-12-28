<p align="center"><img src="docs/images/icon.png" width="112" alt=""></p>
<h1 align="center">DuoSpeed</h1>
<p align="center">Measures how much UDP your Wi-Fi carries between a Linux PC and an iPhone or iPad.</p>
<p align="center">
  <a href="https://github.com/DerekDefense/DuoSpeed/releases/latest"><img src="https://img.shields.io/github/v/release/DerekDefense/DuoSpeed" alt="Latest release"></a>
  <img src="https://img.shields.io/badge/iOS%20%7C%20iPadOS-27.1%2B-blue" alt="iOS and iPadOS 27.1 or later">
  <a href="LICENSE"><img src="https://img.shields.io/badge/licence-GPL--3.0-blue" alt="Licence: GPL-3.0"></a>
</p>

<p align="center">
  <img src="docs/images/ipad-results.jpg" width="48%" alt="Example results on an iPad: clean up to 900 Mbps, with a table of rates and a 60-second run">
  <img src="docs/images/ipad-results-dark.jpg" width="48%" alt="The same results on an iPad in dark mode">
</p>

<p align="center">
  <img src="docs/images/iphone-results.jpg" width="32%" alt="Example results on an iPhone">
  <img src="docs/images/iphone-running-dark.jpg" width="32%" alt="A test running on an iPhone, in dark mode">
</p>

<p align="center"><sub>Screenshots show example results on Apple's simulators.</sub></p>

It shares no code with [DuoLight](https://github.com/DerekDefense/DuoLight), so it can tell a slow network from a slow app.

## Features

- **Rising rates** from 400 to 1500 Mbps, in bursts like a game stream or evenly.
- **A 60-second run** at the best rate, to catch trouble that comes now and then.
- **Loss, gaps and a TCP download,** and a sentence on where to look next.
- **A report to share** with the full figures.

## Project status

New. The speeds it can report on real devices and networks still need more testing; reports are welcome.

## Requirements

- iPhone or iPad with iOS or iPadOS 27.1 or later.
- A Linux PC with Python 3 on the same network.
- A Mac to install the app. DuoSpeed isn't on the App Store.

## Installation

Paste `https://github.com/DerekDefense/DuoSpeed` into [DuoLoader](https://github.com/DerekDefense/DuoLoader) on your Mac, choose your device and press Install.

## Getting started

1. On the PC, start the sender (no root needed):

```bash
curl -sL https://raw.githubusercontent.com/DerekDefense/DuoSpeed/main/duospeed.py | python3 -
```

2. It prints the PC's addresses. It uses UDP and TCP port 48123 and answers only addresses on the local network. Press Ctrl-C when done.
3. Open DuoSpeed on the device, enter one of the addresses and tap **Run Test**. It takes about two minutes, the last one a long run at the best rate.

## Reading the results

The screen says which rate the network carried and where to look next. **Share Report** gives the full figures.

A rate that passes shows what the network carries with this test. It doesn't prove that another app receives, decodes and paces its packets in time.

## Building

Open `DuoSpeed.xcodeproj` in Xcode 27.1, choose your own team under Signing and run it on your device.

## Licence

DuoSpeed is free software under the [GNU General Public License, version 3](LICENSE). It comes without any warranty.

[Verifying a release](docs/security.md#verifying-a-release) · [Changelog](CHANGELOG.md) · [Contributing](CONTRIBUTING.md)
