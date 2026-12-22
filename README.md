# Nesos widgets

Pages made by the community for [Nesos](https://github.com/0xS4cha/nesos), the
Dynamic Island for the Mac notch. Each one is a script that prints JSON.

## Install one

In Nesos: Settings › Tools › Script Widgets › **Discover…**. Nesos shows the
code before installing it, and leaves the widget off until you turn it on.

## Propose one

1. Copy a folder of `widgets/` and rename it: `widgets/<id>/<id>.sh`, in any
   language, with a `#!` line.
2. Fill in `widget.json`:

   | Key | Content |
   |---|---|
   | `name`, `author`, `description` | up to 40, 39 and 160 characters; `author` is your GitHub name |
   | `icon`, `color` | an [SF Symbol](https://developer.apple.com/sf-symbols/) and a [Nesos colour](https://github.com/0xS4cha/nesos/blob/main/docs/widgets.md#keys) |
   | `category` | Everyday, Developer, System, Home, Media or Other |
   | `requires` | the commands it needs, such as `jq` |
   | `translations` | optional: `name` and `description` in `es` and `fr` |

   The script can print in the user's language too: `NESOS_LANGUAGE` is `en`, `es` or `fr`.
3. Run `python3 scripts/index.py`, then the script itself, and open a pull request.
   Leave `index.json` alone: it is rebuilt after each merge.

[The keys a widget can print](https://github.com/0xS4cha/nesos/blob/main/docs/widgets.md)

## What gets accepted

Someone reads every line before it is merged, so keep it short and plain.

- It does what its description says, and nothing else.
- It says at the top which service it contacts, and what it sends.
- No personal data, password or key in the script, and none read without saying so.
- No code downloaded and run, none hidden or encoded, no `sudo`.
- Settings are variables at the top of the script.

Found a widget that breaks these rules? Report it privately in the **Security** tab.

## License

[MIT](LICENSE). By proposing a widget, you agree to share it under this license.
