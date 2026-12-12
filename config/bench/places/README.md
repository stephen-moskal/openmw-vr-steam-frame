# Places for the bench

Each file is a list of console commands that `scripts/bench.sh` runs once the save is loaded
(`console=places/<file>` in a matrix), to measure somewhere other than where the save was made.

Two kinds, and the difference matters:

- **`coc`/`coe` files** (`balmora.console`, `vivec.console`, `ald-ruhn.console`, ...) use the console's
  "centre on cell" commands. They put the player at the cell's marker, which is often not in the town:
  `coc "Balmora"` is a bare hillside outside it, `coe 3 -10` is under water beside Vivec's Arena canton,
  `coc "Ald-ruhn"` is out in the Ashlands. Bench series 05 to 09 used these, before screenshots showed where
  they lead. `coc "Seyda Neen"` (the shore by the huts) is the exception.
- **Position files** (`balmora-street.console`, `vivec-canton.console`, `caldera-town.console`, ...) put the
  player where one of the town's own people stands outdoors, a step to one side, facing along the street.
  The positions come from the game's data; series 10 uses them.

Look before you measure: a screenshot of the view (the game's mirror window, `[VR] mirror texture = true`)
says more about what a run measures than the name of the place.
