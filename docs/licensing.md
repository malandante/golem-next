# golem-next and Golem licensing

*Versión en español: [es/licensing.md](es/licensing.md).*

Decision of 6 October 2026.

## Which licence each piece has

| Piece | Licence | Why |
| --- | --- | --- |
| This repository: the `GOLEM.DRV` driver, the `.MT32`/`.GOLEM` commands, the M6 library, the specifications (driver API, Golem protocol, music format), PC tools and tests | MIT (`LICENSE`) | The aim is for it to be the Next's MT-32 music standard. The driver and the M6 library end up inside other people's games; with MIT anyone can use them in closed or commercial games too, keeping only the copyright notice. |
| The mt32-pi fork (`malandante/mt32-pi`, the Golem firmware) | GPL-3.0 | Inherited from mt32-pi. When the firmware is distributed (in the Golem Sound Module, for example) the corresponding source code must be offered. |
| Code derived from ScummVM or another GPL project, should it ever be needed | GPL, in a separate tool | Only for PC tools (extractors of music from original games) that are not linked into any game. Never inside the driver or the M6 library. |
| Games that use golem-next | Whatever their author decides | They are their own code. Using the MIT driver or library imposes nothing. |

Rights holder: Javier Aguilar Saavedra (pseudonym malandante), who publishes
under the Golem Retro brand. The brand is not registered and is not a legal
entity, so the copyright notice is in the person's name; if a company is ever
created, the rights can be assigned to it.

The GPL is not the “least restrictive” of the free licences: it requires any
distributed program that includes the code to be published under the GPL. For
a library linked inside every game, that would have put off anyone who wants
to sell a closed game, and would have worked against adoption as a standard.
The LGPL does not fit either: with statically linked binaries (`.nex`, Z80
code) it requires allowing the game to be relinked, which is impractical here.

## The rule for iMUSE and other third-party systems

The M6 library and the driver may not contain code translated from GPL
projects. iMUSE's behaviour is reimplemented from sources that impose no
licence: the patent US 5,315,057 (expired), public documentation and
observing how existing implementations behave. If ScummVM's code is studied,
the design notes describe behaviour, do not copy structure or code, and cite
their sources.

## What does not go in the repository

Roland ROMs, SoundFonts without a licence to redistribute, music or data from
commercial games (Monkey Island, KQ5), or excerpts of them. Users bring their
own originals; the tools convert them on their own machine.

This sets out general criteria, not legal advice. For the commercial product
(GPL firmware distributed in hardware, the Golem brand and third-party logos)
a professional review is advisable before selling.
