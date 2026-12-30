# Texts Recap 2026: the code that reads your messages

[Texts Recap](https://textsrecap.com) turns your year of texts into a recap, right on your Mac. This is the code that opens and counts your messages, so you can check what it does with them.

| File | What it does |
|---|---|
| `Reader.swift` | Opens your Messages database, read-only |
| `Recap.swift` | Goes through your texts and counts them |
| `Lists.swift` | The words and emojis it looks for |
| `Engine.swift` | Matches phone numbers to your contacts, then hands the counts to the slides |

## What to look for

- **It can't change, send or delete a text.** `Reader.swift` opens the database with `SQLITE_OPEN_READONLY`, and every query is a `SELECT` or a read-only setting.
- **There's no networking code in these files,** and nothing here saves a file.
- **Your messages don't go to the slides.** The slides get counts, dates, names, group chat names, emojis, your top words, and the phone number or email of anyone you haven't saved, so you can name them. It's all in `slides()` in `Recap.swift`, and it stays on your Mac.

## The app has a network permission. Why?

If you inspect the app, you'll see `com.apple.security.network.client`. The slides run in Apple's built-in web view, which needs that permission in a sandboxed app even to show a local page. The slides page itself is set to block every connection (`connect-src 'none'`). Checkout and other links open in your own browser.

You don't have to take our word for it. Turn off your Wi-Fi and the recap still works, or watch the app with a tool like Little Snitch.

## What's not here

This isn't the whole app, so it won't build by itself. These parts are left out, and each cut in the code is marked:

- The slides, music, window and checkout
- The lines that rank the paid slides, which only sort counts this code already made
- The check for whether someone bought the paid slides
- A list of slurs that can never show up as your top word

## Using this code

You're welcome to read it and point out problems. It's published so people can check it, not licensed for reuse in other apps.

Found a problem? Open an issue or email help@textsrecap.com.
