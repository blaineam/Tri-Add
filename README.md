<p align="center">
  <a href="https://wemiller.com/apps/tri-add/"><img src="docs/readme/icon.png" width="128" height="128" alt="Tri-Add's app icon"></a>
</p>

<h1 align="center">Tri-Add</h1>

<p align="center"><b>Mix. Match. Invert.</b></p>

<p align="center">
  <a href="https://apps.apple.com/app/id860253889"><img src="docs/readme/app-store.png" height="44" alt="Get Tri-Add on the App Store"></a>&nbsp;
  <a href="https://wemiller.com/apps/tri-add/"><img src="docs/readme/website.png" height="44" alt="See more on the website"></a>
</p>

<p align="center">
  <img src="docs/readme/hero.webp" width="100%" alt="Tri-Add on four devices: the menu and a round on iPhone, a round on iPad, and the simpler mix mode on Apple Watch">
</p>

Red and green make yellow. If you're mixing paint, that sentence is nonsense. If you're mixing light, it's physics. Tri-Add asks for both, and it changes its mind in the middle of your run.

You get a target color and three bubbles. Drag two of them together. One pair, and only one, makes the target.

## What's in the mix

- **Easy to learn, sneaky later on.** The colors get subtler as you climb, and your peeks at the answer go from two to one to none. They always stay different enough to see.
- **Inversions.** Every so often light becomes paint, or paint becomes light. The screen flips with it, and so does everything you just learned.
- **Friends, near and far.** Play co-op or versus through Game Center, or take your whole turn inside iMessage.
- **Races by link.** Share a link or a QR code, and friends join in any web browser. Everyone gets the same 10 rounds.
- **A round on your wrist.** Apple Watch has its own simpler version, handy in a slow elevator.

## Free, with extras if you like them

Every mode, the classic look and all the accessibility features are free. There are no ads and no tracking.

Optional packs add new looks with their own music, or sets of 20 extra puzzles. You buy a pack once, and you can keep one of them for free. There's also a Player Won subscription that opens every pack while you're subscribed. No pack changes the rules or the scoring.

## Get it

[Download Tri-Add from the App Store](https://apps.apple.com/app/id860253889). You need an iPhone or iPad with iOS or iPadOS 26 or later. The watch app needs watchOS 11 or later.

## Build it yourself

You need a Mac with a current version of Xcode, and [XcodeGen](https://github.com/yonaskolb/XcodeGen) to make the project file. Two more open-source projects have to sit next to Tri-Add, one of them in a folder called `_shared`:

```sh
mkdir paintbox && cd paintbox
git clone https://github.com/blaineam/Tether.git
git clone https://github.com/blaineam/ark.git _shared
git clone https://github.com/blaineam/Tri-Add.git
cd Tri-Add
brew install xcodegen
xcodegen generate
open Tri-Add.xcodeproj
```

Choose your own team under Signing, then press Run. [How Tri-Add works](docs/HOW-IT-WORKS.md) is the tour of the code, the music and the tests.

## It started with a late-night "what if"

One evening, right after high school, **Austin Buck** and **Blaine Miller** had an idea. About 24 hours later it was a finished game. **Crystal Buck** gave it its name.

That was 2014. This Tri-Add is a complete rebuild by Blaine, more than ten years later, and it's still the same app on the App Store. If you played the original, your old Game Center achievements still count.

## Add your color

Bugs, ideas and pull requests are all welcome. [Open an issue](https://github.com/blaineam/Tri-Add/issues), or read [how to contribute](CONTRIBUTING.md) first. We keep things friendly here, and the [code of conduct](CODE_OF_CONDUCT.md) says how. For a security problem, please use **Report a vulnerability** on the Security tab.

## License

Tri-Add's code is free software under the [GNU AGPL, version 3 or later](LICENSE). Read it, learn from it, change it and share it, as long as you pass the same freedoms on.

The name, icon and artwork stay with Tri-Add, and [TRADEMARKS.md](TRADEMARKS.md) explains what that means for a fork. Parts made by other people keep [their own licenses](THIRD-PARTY-NOTICES.md).

<p align="center"><sub>Made by <a href="https://wemiller.com">Blaine Miller</a>, along with <a href="https://wemiller.com/apps/">a whole family of apps</a>.</sub></p>
