# Albatross King

Arcade golf for the MacBook trackpad. Pull one finger back, push it through, and the ball goes.

57 real courses, sorted from easy to brutal, with 11 games. Play alone against bots, take turns on one Mac (up to four players), or join up to six Macs with a code.

![The menu](docs/menu.jpg)

| | |
|---|---|
| ![On the tee](docs/shot.jpg) | ![Picking a club](docs/clubs.jpg) |
| ![Reading a putt](docs/cup.jpg) | ![A lake hole](docs/lake.jpg) |
| ![Choosing where to land from above](docs/top.jpg) | |

This is an early version.

## Play

**In a browser, nothing to install:** https://knm2412.github.io/albatross-king/ has two of the games and ten of the courses, alone or with friends by join code. `web/build.sh` makes it from the same Swift code as the Mac app.

You need an Apple silicon Mac (M1 or newer) with a trackpad and macOS 14 or later.

**Ready to play:** download `Albatross King.zip` from [Releases](https://github.com/knm2412/albatross-king/releases), unzip it and open the app. It is not signed with an Apple developer account, so macOS stops it the first time: go to System Settings, Privacy & Security, scroll down and press Open Anyway.

**Build it yourself** with the Xcode Command Line Tools (`xcode-select --install`):

```sh
./build.sh
open "build/Albatross King.app"
```

| On the trackpad | |
|---|---|
| One finger back, then through | Swing. The further back, the more power |
| Back to A, B or C, through to 1, 2 or 3 | Nine shots, from A1 (slice) through B2 (straight) to C3 (hook) |
| Two fingers side to side | Aim |
| Two fingers up or down | Change club |
| Push through to 1, 2 or 3 | The ball goes by where your finger ends up just past the line |
| Two-finger click | Open the bag, then click a club or a shot |

| On the keyboard | |
|---|---|
| Hold Space | Look ahead while aiming, speed up any shot in the air |
| Click, or V | Pick where the ball lands: move the pointer and click, or set the power with the bar, − and +. The gold line then shows that power |
| Z | Close up of the landing spot, while picking it |
| H | Hide or show the white line at 100% power, while picking it |
| G | Take the flag out of the hole, or put it back |
| Arrow keys | Move the landing spot: left and right, further and shorter. Hold to go faster, Shift for even finer |
| [ and ] | Change club |
| C | Open the bag |
| S | Next shot type |
| F | Change your flag |
| 1 to 4 | Say something to the others |
| M | Sound |
| Esc | Pause |

Shots: Normal, Backspin, Runner, Punch, Stinger, High, Flop and Chip. Each club has the ones that suit it.

The shot depends on the path of your finger, how far back it goes and how fast it comes through. Too slow falls short, too fast goes further but wild. The slope under the ball, the grass or sand and the wind count too. After each shot a small circle shows your swing, with its speed and power beside it.

About twelve drives on every course have trees across the straight way: a wall of pines, giant broad trees, a wild wood, a slanting row or two groves. Those need a big slice (A1) or hook (C3), and the panel lights up the one to use. While the pointer is free you can click any of the nine shots to plan with it.

Every finished round is kept under Scorecards in the menu, and there are ten flags to pick from in Settings.

Putting is the same swing, only shorter. The gold line on the power bar is right for flat grass, so add some uphill and take some off downhill.

## Games

Stroke Play, Match Play, Skins, Points Rush, Knockout, Speed Golf, Short Bag, Storm, Closest to the Pin, Long Drive and Bullseye. The menu says in one line how each is won.

## Courses

All 57 are real, 18 holes each, from Bandon Dunes and St Andrews to Doral and Bethpage Black. The outlines come from OpenStreetMap and the heights from AWS Terrain Tiles.

Two things are changed on purpose, because a trackpad is easier than a golf club: most par 4s and 5s bend more than the real ones, and fairways are tighter and greens steeper. So these are close to the real courses, not exact copies.

The one to five dots come from test golfers playing every hole in this game, wind included. They say how hard a course is here, not in real life.

Albatross King is not connected with or endorsed by any of these clubs. Course names belong to their owners.

Map data © OpenStreetMap contributors, available under the Open Database License (openstreetmap.org/copyright).

## Sound

The birds, the swing and the hits are real recordings from freesound.org, all CC0 (free for any use): birds by [studiogreenhill](https://freesound.org/s/726349/), swing by [JaredPaulOW](https://freesound.org/s/595067/), hits by [Scottrex05](https://freesound.org/s/593483/), [Jarryd28](https://freesound.org/s/655867/), [Mikes-MultiMedia](https://freesound.org/s/402994/), [fluctuating_frequency](https://freesound.org/s/622415/) and [MioMeg](https://freesound.org/s/707022/), the putt by [170129](https://freesound.org/s/408260/), the ball in the cup by [Scottrex05](https://freesound.org/s/593482/), and the applause by [craigsmith](https://freesound.org/s/479967/) and [kyles](https://freesound.org/s/455659/).

A perfect hit cracks, one pushed left thuds, and one pushed right clicks.

## Bots

Press + Bot in the menu, then press its label to pick Rookie, Regular or Pro.

## Play together

**This Mac**: type the names and pass the trackpad round.

**Play Online**: one player presses Get a Code and sends it to the others, who type it in and press Join. Everyone needs the same version of the game. Games on the same Wi-Fi also show up in a list, no code needed; macOS asks once if Albatross King may find devices on the local network.

Join codes go through free public message servers. What is sent is scrambled with a key made from the code, but those servers can be slow or go down.

## Check it

```sh
./test.sh
```

This runs the clubs, every hole, the rules, the swing and the link between Macs. These play the finished game with made-up fingers and never show a window:

```sh
.build/release/PinHigh --shots TestResults/shots --course 1   # a round for two, with pictures
.build/release/PinHigh --pair --mode 0                        # two games joined over the network
.build/release/PinHigh --quiet --clicks                       # presses every button, club and shot
.build/release/PinHigh --air sounds                          # checks the birds and the hits
.build/release/PinHigh --bench                                # drawing speed
```

     