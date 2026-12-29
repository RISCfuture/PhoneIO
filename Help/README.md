# The PhoneIO Helper Help book

`PhoneIO Helper.help` is the Apple Help book the helper ships, in English only.

```text
PhoneIO Helper.help/Contents/
  Info.plist                 book metadata; identifier stamped at build
  Resources/
    help-icon.png            the app's icon, at 128 pixels
    en.lproj/
      index.html             the landing page and table of contents
      *.html                 one article per topic
      phoneio-help.css
```

The **Build Help Book** phase of the Helper target runs `Scripts/build-help-book.sh`, which copies
the book into the app, stamps its identifier and builds the search index. The book stays outside
every synchronized group, because Xcode would treat each page as a loose resource.

## Writing a page

A new page needs `<meta name="robots" content="index, anchor">` in its `<head>` and an
`<a name="…">` matching its file name. The anchors the app opens are named in
`PhoneIO Helper/Help/HelpAnchor.swift`, and the build fails when that enum names one the book doesn't
define. An anchor part-way down a page lands at the top of the page, so give anything a help button
opens its own page.

Write menu paths and control labels exactly as the app shows them, with `&#9656;` between menu
levels and `<strong>` around every label. When a label or a default changes in the app, search the
book for the old one.

To preview styling and copy, open `en.lproj/index.html` in a browser.

## When an edit doesn't show up

`helpd` serves its own copy of the book, keyed on the app's version, so rebuilds are ignored until
that copy is dropped:

```sh
Scripts/purge-help-cache.sh
open "help:openbook=codes.tim.PhoneIO.Helper.help"
```

Open the book at its root before clicking a help button; until `helpd` has registered it, an anchor
reports that the content is unavailable.
