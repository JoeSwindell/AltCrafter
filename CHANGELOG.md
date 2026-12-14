# AltCrafter 0.3.1

## Fixed
- Hovering one of your characters or a guildmate in the **Guild** tab no longer throws a Lua
  error ("attempt to call a nil value" in UI.lua). The tooltip now shows each profession with its
  number of gear recipes.

# AltCrafter 0.3.0

## New: guild sharing
- **Guildmates who run AltCrafter share what their characters can craft.** When you log in, your
  guild gets the gear recipes of your characters in that guild, and you get theirs. Only what
  changed is sent again.
- **Guild crafters** checkbox: guildmates' pieces show in Gear and Sets by level, marked with a
  blue *. Item tooltips name them too.
- New **Guild** tab: your characters in the guild, each with a Shared / Hidden button, and your
  guildmates' crafters by profession. The search box finds a crafter, a profession or an item.
- **Ask a guildmate** to craft a piece. The request reaches them right away if they're online,
  otherwise the next time they log in. You can say you'll send the reagents. They get the same
  reminder, profession-window list and Send to mail button as for your own alts, and you're told
  when they accept (with the reagent list), decline or mail it. Either side can cancel.
- Everything goes over the guild addon channel and names characters by their unique ID, so
  guildmates with the same first name are never mixed up.
- New commands: `/altc guild` opens the Guild tab, `/altc sync` sends your crafters to the guild now.

# AltCrafter 0.2.2

## Fixed
- **Characters with the same first name no longer overwrite each other.** Characters were saved
  by first name only, so two characters named "Easy" (with different surnames) shared one entry.
  Each character is now saved under its own unique character ID, and shown and mailed by its full
  name, surname included.
- Your existing saved data moves over by itself: the first time each character logs in, the data
  saved under its first name moves to it, if it was saved for the same class. If two of your
  characters share a first name, log in on each one once and open its profession windows again.
- Forgetting a character also removes its crafting requests.

# AltCrafter 0.2.1

## Changed
- Releases now upload to CurseForge automatically. No changes in the game.

# AltCrafter 0.2.0

## New: crafting requests
- **Ask button** on every piece in "Gear for <alt>". It asks the character who knows the
  recipe to craft it for that alt. Click it again ("Asked") to cancel.
- **Requests tab** lists every request by crafter, with its state (to craft, made, in the mail)
  and whether the crafter has the reagents in their bags. Hover a request for the full reagent
  list.
- **Reminder at login.** When you log in on a crafter, a small window lists what your alts have
  asked for. When you log in on an alt, it tells you when a crafter has mailed you something.
- **Minimap badge** shows how many requests the character you're on has to make. The button's
  tooltip lists them.
- **Beside the profession window**: a list of the requests for that profession, with a
  "Show recipe" button that selects the recipe.
- **At the mailbox**: a "Send to <alt>" button for each finished piece. It switches to Send Mail,
  fills in the name and subject, and attaches the item. You click Send.
- A request clears by itself once the alt has the item in their bags or is wearing it.
- Reagents are recorded when you open a profession window. Open your crafters' windows once
  more to see reagents for requests.

# AltCrafter 0.1.3

## Changed
- Hovering a piece for another character no longer shows the game's "compare with what you're
  wearing" tooltips. Your own gear doesn't matter for an alt. Instead, the tooltip lists what
  that alt was wearing in the slot when last logged in. Comparison still works as usual for
  gear for the character you're logged in on.
- Pieces in Sets by level don't show the comparison tooltips either.

# AltCrafter 0.1.2

## Fixed
- **Gear now matches the class's stats.** Items whose main stats the class doesn't use are no
  longer suggested, so a warlock isn't shown Strength gear and a rogue isn't shown Intellect
  gear. Stamina, armor and weapon damage count as fine for everyone. Each class's stats are
  the ones it weighs in its score.
- Sets by level only lists an alt under "For:" when most of the set's pieces carry stats that
  alt uses.
- Stats are now also read from the item tooltip, so spell damage, healing, crit, hit and mana
  regen given as "Equip:" lines count towards the score. Caster gear was scored too low before.
- A lone matching piece in Sets by level shows its full item name.

# AltCrafter 0.1.1

## New
- **Minimap button.** Left-click opens AltCrafter, right-click opens Sets by level, drag it to
  move it around the minimap. Its tooltip shows how many characters are recorded.
- **Minimap button** checkbox at the bottom of the window to hide or show it again.

# AltCrafter 0.1.0

First alpha.

## Features
- **Remembers your characters**: class, level, race, faction, professions with skill rank, and
  the gear each one wore when last logged in. Updates on login, level up, gear change and
  profession change.
- **Records what each character can craft** whenever you open one of their profession windows
  (works with both the modern and the classic profession window).
- **Gear for an alt**: pick a character on the left to see every piece of gear your other
  characters can craft for them, grouped by slot. Each piece shows its required level, a score
  for that class, how much better it is than what they wear now, and who makes it. The best
  piece per slot is starred.
  - Level range button: wearable now, now + next 5 levels, next 10 levels, or all levels.
  - "Upgrades only" hides pieces that are worse than what they wear.
  - Only gear the class can wear is shown (armor type by level, weapon types, shields).
  - Bind-on-pickup pieces are only offered to the crafter; crafters on another realm or faction
    are left out.
- **Sets by level**: everything your characters can craft, grouped into real item sets
  (`[Set]`, read from the item's tooltip) and matching same-named pieces (`[Matching]`, such as
  all the "Runecloth" pieces), in 10-level ranges. Each group shows its armor type, level range
  and which of your alts it suits; click to list the pieces and who makes each.
- "Recipes not learned yet" shows recipes a crafter could still learn, where the client lists
  them.
- Item tooltips everywhere say which of your characters can make the item.
- Right-click a character in the list to forget them.
- Commands: `/altc`, `/altc sets`, `/altc scan`, `/altc list`, `/altc forget <name>`.
