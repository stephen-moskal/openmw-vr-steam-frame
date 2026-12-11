# Controls

Since release 1.1.0, OpenMW-VR binds the Steam Frame controllers natively. Every button is its own input
and does what its printed label suggests: the layout follows OpenMW's own gamepad defaults, with the
motion controls OpenMW-VR adds on top.

## In the world

Your hands are tracked. A drawn weapon is swung with your arm, and spells and bows go where your hand
points. The buttons do the rest:

| Input | Right-handed (default) |
|---|---|
| Left stick | Move. Click: toggle sneak |
| Right stick | Left and right: turn (snap by default; smooth is a setting). Click: always run |
| Right trigger | Use what is in your hand: attack, cast, shoot |
| Left trigger | Jump |
| Right grip (hold) | Laser pointer, for doors, containers, items and people |
| A | Activate what the pointer is on (the right trigger does the same while the pointer is out) |
| B | Inventory |
| X | Ready or sheathe your weapon |
| Y | Ready or put away your spell |
| Right bumper | Quick-key radial menu |
| Left bumper | Journal |
| D-pad up, right, down, left | Quick keys 1, 2, 3, 4 |
| Left grip (hold) | Sneak while held |
| View (left) | The VR menu: quick save and load, rest, journal, recenter. Hold: recenter your view |
| Menu (right) | The game menu: save, load, options, quit |

To open a door or pick something up, hold the right grip to bring out the pointer, aim, and press A or
pull the trigger. While the pointer is out the trigger does not attack. Let go of the trigger before the
grip: if the grip goes first with a weapon or spell readied, the held trigger counts as an attack.

## In menus

Menus float in front of you and the pointer is always out.

| Input | Does |
|---|---|
| Right trigger, or A | Click what the pointer is on |
| Right stick up and down | Scroll |
| B, or View | Back: close the window or menu that is open |
| Menu | Close the menu; from the game, open the game menu |

## Left-handed

Turn on `left handed mode` in the `[VR]` section of `~/.config/openmw/settings.cfg`. The layout is mirrored
the way SteamVR mirrors these controllers: sticks, triggers, grips and bumpers swap hands, the D-pad
takes over from the face buttons (down for A, right for B, left for X, up for Y), and View and Menu swap.

| Input | Left-handed |
|---|---|
| Right stick | Move. Click: toggle sneak |
| Left stick | Turn. Click: always run |
| Left trigger | Use what is in your hand; click at the pointer |
| Right trigger | Jump |
| Left grip (hold) | Laser pointer |
| D-pad down / right / left / up | Activate / inventory (back) / weapon / spell |
| Left bumper | Quick-key radial menu |
| Right bumper | Journal |
| Y, B, A, X | Quick keys 1, 2, 3, 4 |
| Right grip (hold) | Sneak while held |
| Menu (right) | The VR menu. Hold: recenter |
| View (left) | The game menu |

## Changing the bindings

In the game: **Options → Scripts → OpenMW VR Input settings**. Click a binding, then press the input you
want. Each binding holds one input per controller. The same page has snap or smooth turning, the snap
angle, the stick dead zone, and physical sneaking (crouch to sneak).

Quick save and quick load are in the list too, unbound by default.

## If you played release 1.0

Release 1.0 had no Frame bindings: SteamVR presented the controllers as Oculus Touch, which made B, X and Y
one button and three D-pad directions another. Your saved bindings from 1.0 are kept as they are for
that emulated controller, and the Frame gets the defaults above the first time you start 1.1.0.
