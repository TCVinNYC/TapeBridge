# Privacy and security

## Privacy

Your tapes stay on your Mac. TapeBridge has no account, no analytics and no crash reports.

It uses the internet for two things, both on GitHub:

- **New versions.** Once a day, when you use the app, it asks for the newest version number. You can turn this off in Settings. It never
  downloads or installs a new version: you get a link.
- **AI models.** When you click **Get** beside a model in Improve, it downloads that model. Models run on your Mac, and can be
  deleted in the same place.

As with any website, GitHub sees your IP address. No cookies are sent, and nothing about you, your Mac or your tapes.

Links to websites open in your browser, and only when you click them.

**Help › Copy Technical Log** puts the log on the clipboard and nowhere else. It can contain file names, so look through it before you post it.

## Security

TapeBridge needs no administrator password, installs no driver, and accepts no connections. Everything it opens is
treated as untrusted:

- **Adapters.** Damaged or unexpected USB data is counted and dropped.
- **Movies.** They are read by FFmpeg in a separate program. It is started with a list of arguments, never through a shell.
- **AI models.** Downloads must match a SHA-256 in the source code. Model files of your own are read as numbers only,
  even the kinds that could contain a program. See [the rules for models](docs/models.md#rules).

FFmpeg, x264 and libusb are inside the app and only updated with it, so use the newest version of TapeBridge. This is a new
project, and no one has audited it.

## Reporting a problem

Use **Report a vulnerability** under the repository's Security tab. If that isn't there, open an issue that asks for a
private way to get in touch, without any details. Please don't post private recordings.
