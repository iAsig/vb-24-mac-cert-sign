# VB24 Sign - Certificate

**The Mac version of QAgent**, for signing documents in VB24 Business (Victoriabank) with your bank certificate.

QAgent, the signing helper the bank provides, runs only on Windows. This is a small native menu bar app that does
the same job on macOS.

> Unofficial. Not made, endorsed or supported by Victoriabank or QSystems. The logo belongs to Victoriabank.
>
> **Status:** certificate import and the connection from the bank page work. Signing is verified against OpenSSL,
> but a signature made on a Mac has not yet been confirmed as accepted by the bank.

## How it works

| Step | Who does it |
|---|---|
| Log in | The browser, with the certificate in your macOS keychain. This app is not involved. |
| Sign | The bank page sends the document text to this app, which signs it and returns the signature. |

The page calls `https://web.qagent.qsystemsglobal.com:48443`. That name resolves to `127.0.0.1`, so the request
never leaves your Mac.

## Install

Needs macOS 15 or later and the Xcode Command Line Tools (`xcode-select --install`).

```sh
./scripts/build-app.sh
mkdir -p ~/Applications
ditto "dist/VB24 Sign - Certificate.app" ~/Applications/"VB24 Sign - Certificate.app"
open ~/Applications/"VB24 Sign - Certificate.app"
```

At first start the app asks you to:

1. **Trust the local connection.** The HTTPS certificate is made on your Mac and is valid for that one name.
2. **Import your `.pfx`.** It goes into your login keychain. If you export it from Windows, choose
   **TripleDES-SHA1**, because macOS cannot import AES files.
3. **Choose a signing password.** You type it on the bank page each time you sign.

Then quit the browser completely (Cmd+Q), reopen it, and pick your certificate when the bank asks. If Chrome asks
for access to your local network, allow it.

## The three passwords

| # | Password | When you need it | If you forget it |
|---|---|---|---|
| 1 | **Certificate file (`.pfx`)** | Once, when importing the certificate into the app | Export again with a new password if Windows allows it, otherwise ask the bank to reissue |
| 2 | **VB24 Business web login** | Each time you log in to the bank's site | Only the bank can reset it |
| 3 | **Signing password** (VB24 Sign) | Each time you sign, when the bank page asks | Menu bar icon → **Change Signing Password…** |

Passwords 1 and 3 are independent: the first opens the `.pfx` file, the second allows this app to sign. You may choose
the same text for both, but changing one does not change the other.

You choose the signing password in this app. It is separate from the one in QAgent on Windows. macOS may also ask for
your **Mac password** the first time the browser or this app uses the certificate; choose **Always Allow**.

## Menu bar indicator

| Dot | Meaning |
|---|---|
| Green | Ready to sign |
| Orange | Running, setup not finished |
| Red | Not running; the menu says why. The app retries every 5 seconds |

**Last request** in the menu shows the last command from the bank page and its result:

| Result | Meaning |
|---|---|
| `SingDocument: OK` | Signed (the spelling is the bank's) |
| `error 400` | No password set in the app, or none typed |
| `error 401` | Wrong password, or too many wrong ones: wait 30 seconds |
| `error 405` | The bank asked for a certificate that is not imported here |

A database error from the bank right after signing can mean the password was wrong: when signing from the document
list, the page submits the error text in place of the signature.

## Security

- Listens on `127.0.0.1` only and answers only the bank's pages (`Server.bankOrigins`).
- Signs only with certificates imported through the app. The private key stays in the keychain.
- The password is stored as a salted PBKDF2 hash. Passwords and document text are never logged.
- Signatures use RSA PKCS#1 v1.5 with SHA-1 over UTF-16LE text. SHA-1 is dated, but it is what QAgent produces.
- Never commit a `.pfx`. `.gitignore` excludes them.

## Development

```sh
./scripts/check.sh                # style check and end-to-end tests (own certificate and keychain)
swift scripts/make-icons.swift    # regenerate icons from the logo
```

| Path | Contents |
|---|---|
| `Sources/VB24SignCore` | Local HTTPS server, commands, keychain, settings |
| `Sources/VB24Sign` | Menu bar app |
| `Tests/VB24SignCoreTests` | End-to-end tests |

Builds are signed ad hoc, so macOS may ask for keychain access again after each rebuild. The POS-terminal commands
of QAgent are not implemented.
