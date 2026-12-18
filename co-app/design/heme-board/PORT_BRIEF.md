# Heme v2 port brief (shared by all workers)

## What this is
A native SwiftUI iPhone app (iOS 17, Swift 5 language mode, no default actor isolation) that predicts
carbon monoxide room by room from a portable generator placed outside a house. It was called
GenSpot; the student (eric) renamed it **Heme**. He approved a new design (the "Heme v2" board) and
asked for it to be ported into the code. Type names (GenSpotApp, GenSpotCO, GenSpotModelError ...),
the bundle id and file names stay as they are. Only user-facing text says "Heme".

- Code (cloud master): /mnt/project-files/co-app/ios/GenSpot/
- Untouched copies of every view from before the port: /mnt/project-files/co-app/ios/backup-pre-heme/
- Design board frames (440 pt wide iPhone screens): /mnt/project-files/co-app/design/heme-board/<Frame>.dc.html
  Frames: Main (= launch), Home, Scan-ready, Scanning, Scan-summary, Check-openings, Openings-checked,
  Rooms-and-openings, Set-north, Place, Place-AR, Results-higher, Results-cant-tell, Results-lower,
  Results-empty, Safety. They are HTML with big inline SVGs. To read one, strip the SVGs first, e.g.
  `python3 -c "import re,sys;s=open(sys.argv[1]).read();print(re.sub(r'<svg.*?</svg>','[SVG]',s,flags=re.S))" FILE`
  and look at the SVGs separately only when you need a scene's colours or geometry.

THERE IS NO SWIFT COMPILER IN THIS CONTAINER. Your edits are built later in Xcode on eric's Mac, and
every failed build costs eric time. Write conservative, boring, compile-first SwiftUI that matches
the patterns already in the file. No new packages, no new Info.plist keys, no iOS 18-only APIs
(e.g. no `.onScrollGeometryChange`, no `MeshGradient`, no `@Entry`, no `Text` interpolation of
`Text` with `.foregroundStyle`). iOS 17 APIs are fine (`.onChange(of:) { old, new in }`, `.scrollTargetBehavior`,
`ContentUnavailableView`, `.sensoryFeedback`, `PhaseAnimator`, `.contentTransition`).

## The Heme v2 look (what the board shows)
- Open black layout, no boxed cards. Sections are separated by a thin 0.5 pt top hairline (white 0.14).
- A soft white radial glow at the top of each screen (`TopGlow()` in Theme.swift).
- Titles: Outfit Light 30 with a soft white glow, then a short UPPERCASE mono caption, letter-spacing 1.5,
  white ~0.38-0.55 (`ScreenTitle(title:caption:)`, `MonoCaption`).
- Accents that used to be blue are now cool white ICE #DCDFE8 (`Theme.ice` already is this colour).
- Primary actions are unboxed glowing text with a trailing arrow ("Start →", "Predict CO →") —
  `GlowButton(title:color:...)`. Amber actions stay amber. Secondary actions are small ICE text links
  (`QuietLink`).
- Very little text. eric said there was too much text: each screen is a title, a short mono caption,
  the picture, and one glowing action, plus small links. Cut explanatory paragraphs down to what the
  board shows. When a sentence carries a safety rule (see below), keep it, short.
- Risk colours are kept: Higher = Theme.danger red, Can't tell = Theme.amber, Lower = Theme.lowCO green.
  The amber 20 ft rings around the house are kept. The generator exhaust stays orange (Theme.ember).
  The air / airflow lines become white (Theme.airWhite #F6F6FE → Theme.airGrey #8C8C94), flowing.
- Headings Outfit (fonts .gsHero, .gsTitle, .gsLead, .gsHeadline, .gsAction); body stays SF (.gsBody,
  .gsCaption); numbers/labels mono (.gsMono, .gsTag).

## Theme API you can use (App/Theme.swift — READ IT FIRST, DO NOT EDIT IT)
Colours: Theme.background, panel, hairline, text, dim, caption, faint, ember, amber, ice, lowCO,
danger, airWhite, airGrey, co(t), color(for: RiskLevel), symbol(for:), shortLabel(for:).
Spacing Theme.Space.xs/sm/md/lg/xl/xxl/barClearance, Theme.Corner.small/control/card/bar.
Fonts: .gsHero .gsTitle .gsLead .gsHeadline .gsAction .gsBody .gsCaption .gsFootnote .gsMono .gsTag .gsLink.
Components: GlowCard { } (now an open section with a top hairline), Hairline(), PressableStyle(),
GlowButton(title:systemImage:color:hint:isDisabled:showsArrow:action:), QuietLink(title:color:hint:action:),
ScreenTitle(title:caption:), MonoCaption(_:color:), HemeLogo(width:), TopGlow(), Tag(text:color:),
SectionLabel(_:), RiskBadge, SkeletonBox(corner:), EmptyStateCard, ProgressLine, Haptics.*.
If you need a helper that is not there, define it `private` (or `fileprivate`) inside YOUR file with a
name unlikely to clash (prefix it with your screen, e.g. `ScanHairRow`). Never add a new top-level
internal type unless your brief says so; other workers are editing other files at the same time.

## Hard rules (do not break)
1. Presentation only. Do not change app logic, AppState calls, bindings, prediction, the decision rule,
   thresholds, or what each button does. Every action that exists today must still be reachable
   (it may move into a small QuietLink or a menu, but it must exist).
2. Safety wording: the app never calls a spot "safe". The only three answers are
   "Higher risk" / "Can't tell" (move it farther) / "Lower predicted CO". Keep these lines somewhere on
   the relevant screens, short: the 20 ft (6.1 m) minimum from the house; "Lower" is "not the same as safe";
   always run a battery CO alarm; feel dizzy or sick → get to fresh air and call 911; never run it
   indoors, in a garage, or under a window. Keep the scan-stays-on-phone line where it already is.
3. Keep accessibility: labels, hints, `.isHeader` traits, 44 pt minimum tap targets, Dynamic Type
   (use relative fonts; let long text wrap). Update any "GenSpot" in user-facing strings and
   accessibility labels to "Heme".
4. Only edit the files you own. Do not change any type's name or any `init`/func signature that other
   files call (grep /mnt/project-files/co-app/ios/GenSpot/ for a symbol before changing it).
5. Shared folder rules: /mnt/project-files is a network mount. Always scope searches to
   /mnt/project-files/co-app/ios/GenSpot/ or the board folder (never search all of /mnt/project-files),
   use trailing slashes on directory paths, and after writing a file wait ~10 s and re-read it to make
   sure the write landed.

## Before you finish
- Re-read every file you changed top to bottom as a compiler would: balanced braces/parens, every
  symbol exists (grep it), argument labels match the declarations, `some View` bodies return one view,
  ViewBuilder `if/else` branches fine, no stray `return` in ViewBuilders, string interpolation valid,
  no Swift 6-only syntax. Also run a quick Python brace/paren/bracket balance check that skips string
  literals and comments.
- Reply with: files changed; per screen, what changed visually; every new or changed user-facing
  string (quoted); anything from the board you could not do; and any line you are not 100% sure compiles.
