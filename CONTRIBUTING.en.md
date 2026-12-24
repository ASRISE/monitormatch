# Contributing

[日本語](CONTRIBUTING.md)

## Report a problem

Use the [bug report form](https://github.com/ASRISE/monitormatch/issues/new?template=bug.yml). The number of displays, their arrangement and resolutions, and your macOS version let us recreate the setup.

Nobody has checked stacked displays, three or more displays, Intel Macs, or macOS 13 to 26 yet. Hearing that it works there helps too.

### Record the movement

If the pointer freezes, shakes or lands in the wrong place, a recording build can show why.

1. Build with `./scripts/build.sh --record`. Quit your usual copy of Monitor Match, then run `open dist/MonitorMatch.app`.
2. Line up your displays and use them until the problem appears.
3. Run `dist/MonitorMatch.app/Contents/MacOS/MonitorMatch --log-report` and paste what it prints into the report.

The log stays in `~/Library/Logs/MonitorMatch/` and is not sent anywhere. It holds pointer positions near the edges and their times. You can delete the folder afterwards.

## Change the code

- You need macOS 13 or later and the Command Line Tools. The commands are under [Development in the README](README.en.md#development).
- For a large change, please open an issue first.
- Calculations go in `Sources/MonitorMatchCore`, with tests. Make sure `swift test` passes.
- If you change the interface, run `./scripts/snapshots.sh` and look at the pictures in Japanese and English, in both light and dark (`-dark`).
- We don't take changes that ask for more permissions, use the network or read the keyboard.
- Please don't copy code from other products. Your changes are published under this repository's [MIT License](LICENSE).

Reports and code are welcome in Japanese or English.
