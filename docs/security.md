# Security

DuoSpeed connects to the PC whose address you enter, on your local network. The sender on the PC answers only addresses on the local network.

## Verifying a release

To check a release yourself, download `DuoSpeed.ipa`, `checksums.txt` and `checksums.txt.sig` into one folder. In Terminal, in that folder:

```bash
echo 'DerekDefense ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIHJZagaoJl9LbKsp+0wJd/fQgw4AWiXMCn3V6ZIxzC58' >allowed
ssh-keygen -Y verify -f allowed -I DerekDefense -n duo-release -s checksums.txt.sig <checksums.txt
shasum -a 256 -c checksums.txt
```

The first answer has to be *Good "duo-release" signature for DerekDefense*, the second *DuoSpeed.ipa: OK*. The first line of `checksums.txt` has to name `DerekDefense/DuoSpeed` and the version.

With [GitHub's CLI](https://cli.github.com), this confirms that a file was built by this repository's release workflow:

```bash
gh attestation verify DuoSpeed.ipa --repo DerekDefense/DuoSpeed
```

The IPA is unsigned. The tool that installs it signs it with your own Apple account.
