# Nesos widgets

Pages made by the community for [Nesos](https://nesos.sacha-dev.me), the free
Dynamic Island for the Mac notch. Each one is a script that prints JSON.
See them all in [the gallery](https://nesos.sacha-dev.me/widgets/).

## Install one

In Nesos: Settings › Widgets › **Discover**. Each widget shows what it looks like,
the commands it needs and the sites it calls, with its code one click away.
**Install** turns it on, and its options are there to fill in.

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
   | `contacts` | the sites the script calls, such as `api.example.com`; `[]` for none |
   | `options` | optional: what the user can set, see below |
   | `translations` | optional: `name` and `description` in `es` and `fr` |

   The script can print in the user's language too: `NESOS_LANGUAGE` is `en`, `es` or `fr`.
3. Add `example.json`: what your script prints, with invented data. Nesos draws it
   as the preview. `example.es.json` and `example.fr.json` are optional.
4. Run `python3 scripts/index.py`, then the script itself, and open a pull request.
   Leave `index.json` alone: it is rebuilt after each merge.

### Options

Nesos shows a form and passes each answer in `NESOS_OPTION_<id>`. Give the script the
same default, so that it also runs in Terminal: `CITY=${NESOS_OPTION_CITY:-Paris}`.

```json
"options": [
  { "id": "CITY", "type": "text", "title": { "en": "City", "fr": "Ville", "es": "Ciudad" }, "default": "Paris" }
]
```

| `type` | Field | What the script gets |
|---|---|---|
| `text` | a line of text | the text |
| `choice` | a menu of `choices`, each with a `value` and a `title` | the value |
| `list` | several texts, `choices` being suggestions | one a line |
| `dates` | days with a name | `2027-06-21 Summer`, one a line |
| `zones` | cities | `Europe/Paris`, one a line |
| `secret` | a hidden text, for a key or a password, kept in the keychain (Nesos 0.9.0 and later) | the text; `default` must be `""` |

`title` and `help` are a text, or one for each language. Always quote these
variables in the script: people can type anything.

[The keys a widget can print](https://github.com/0xS4cha/nesos/blob/main/docs/widgets.md)

## What gets accepted

Someone reads every line before it is merged, so keep it short and plain.

- It does what its description says, and nothing else.
- It says at the top which service it contacts, and what it sends.
- No personal data, password or key in the script, and none read without saying so.
- No code downloaded and run, none hidden or encoded, no `sudo`.
- Its settings are `options`, with their defaults at the top of the script.

Found a widget that breaks these rules? Report it privately in the **Security** tab.

## License

[MIT](LICENSE). By proposing a widget, you agree to share it under this license.
