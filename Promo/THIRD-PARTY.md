## Music (v5)
"Try Me" by Arulo, from [Mixkit](https://mixkit.co/free-stock-music/trap/) (file https://assets.mixkit.co/music/235/235.mp3, 1:50,
3,518,379 bytes), under the [Mixkit Stock Music Free License](https://mixkit.co/license/#musicFree), read on 2026-12-24.

- **Allowed**, free of charge, commercially or not: copying, modifying, distributing and publicly performing it on any web or social media
  platform, including YouTube, podcasts and online ads. No credit is required.
- **Not allowed:** TV or radio broadcast, CDs and DVDs, video games, remixing it or using it in a music-only track, claiming it as one's own,
  registering it with a rights-management service (Content ID and similar).
- The [user terms](https://mixkit.co/terms/) (revised 2025-10-02) don't allow passing the song on by itself. The track and the film's mix are
  therefore not in Git (`public/studio/audio/`), and this repository's licence does not cover the music in the finished films.
- **In the film:** eight bars left out in one place, two bars repeated in another; it ends on two of the song's own hits, whose chord and bass
  note are held until they fade.
- If a platform raises a claim on the music, Mixkit asks for the details at team@mixkit.co.

## Desktop picture (v5)
`macbook11.jpg`, `studio11.jpg` and `studio11-hd.jpg` in `public/studio/wallpaper/` are our own renders (Blender). The shape of the ground is real: Jenny Lake and the
Teton Range in Wyoming, from the elevation data of the U.S. Geological Survey's [3D Elevation Program](https://www.usgs.gov/3d-elevation-program)
([record](https://www.sciencebase.gov/catalog/item/543e6b86e4b0fd76af69cf4c): "All 3DEP products are public domain"), read on 2026-12-24. Where forest
stands and how light the rock is follows the public domain aerial imagery of The National Map (USGS, USDA). No credit is required. Snow, cracks in
the rock, trees, water, light, sky and clouds are made by us. No photograph is in the picture. `*-soft.jpg` and `*-tint.jpg` beside them are small blurred copies.

## Multisway v5 sound effects
Recordings cut, filtered, enveloped, speed-adjusted and layered; every other sound is synthesised for the film.

[CC0 1.0](https://creativecommons.org/publicdomain/zero/1.0/), Freesound previews located via Openverse with licence filter CC0:

- 347544: [Mouse click sounds](https://freesound.org/people/Masgame/sounds/347544/) by Masgame (mouse, latch)
- 344220: [Macbook Keyboard Sound](https://freesound.org/people/VSokorelos/sounds/344220/) by VSokorelos (keys)
- 319154: [Index Card Flips](https://freesound.org/people/cmorris035/sounds/319154/) by cmorris035 (stacks of windows)
- 351256: [Deep Whoosh #1](https://freesound.org/people/Kinoton/sounds/351256/) and 369502: [Deep Whoosh #3](https://freesound.org/people/Kinoton/sounds/369502/) by Kinoton (launch, camera)
- 446010: [Backwards Whoosh](https://freesound.org/people/SlavicMagic/sounds/446010/) by SlavicMagic (the opening's fall)

Public domain, released by their authors on pdsounds.org, from Wikimedia Commons:

- [Book, paper, pages, assorted](https://commons.wikimedia.org/wiki/File:Book_paper_pages_assorted.ogg) by stephan (folder, page, fingertip)
- [Turning a page](https://commons.wikimedia.org/wiki/File:Turning_a_page.ogg) by planish (paper)
- [Hardcover books dropped](https://commons.wikimedia.org/wiki/File:Hardcover_books_dropped.ogg) by stilgar (the weight under the attachment)

Earlier cuts only: Freesound 51038 (RutgerMuller), 322250 (Paul368), 60007 and 60026 (qubodup), 495390 (Nox_Sound), all CC0.

## Desktop Kit (pointer motion, v5)
[Desktop Kit](https://github.com/kelano86/desktop-kit), commit 245f16d, MIT License, Copyright (c) 2026 FreshStack.
`src/v5/kit.tsx` (`pointerPath`) follows the motion of its cursor (`kit/src/desktop/Cursor.tsx`, `cursorAt`):
the travel time of 8 + distance/55 frames, the bezier(0.32, 0, 0.14, 1) travel curve, the sideways bow of
7 % of the distance, and the 14 % press scale. The code is our own; no file was copied.

## Remocn (type screen ideas, v5)
[Remocn](https://github.com/Remocn/remocn), commit 7a7e03f, MIT License.
`src/v5/card.tsx` (`TypeScreen`) borrows two ideas from its typography components: words that slide in
and push the line so it stays centred (`kinetic-center-build`), and a line that rises out of a mask
(`mask-reveal-up`), with its enter curve bezier(0.22, 1, 0.36, 1). The code is our own; no file was copied.

## Photographs in the folder "Coast walk" (v5, R10)
Six photographs from Wikimedia Commons, cropped 5 to 4, scaled down and slightly graded, in `public/studio/folder/`. All are
dedicated to the public domain with [CC0 1.0](https://creativecommons.org/publicdomain/zero/1.0/); no credit is required.

- `lighthouse.jpg`: [Portland Head Lighthouse at a distance](https://commons.wikimedia.org/wiki/File:Portland_Head_Lighthouse_at_a_distance.jpg) by BorealFox, 2024, CC0 (tiny figures at the foot of the tower covered with a piece of the hedge)
- `cove.jpg`: [Lone Surfer (Unsplash)](https://commons.wikimedia.org/wiki/File:Lone_Surfer_(Unsplash).jpg) by George Hiles, 28 February 2017, CC0 (on Unsplash before its licence changed in June 2017; the surfer is cropped away)
- `boardwalk.jpg`: [Wooden path to the beach (Unsplash)](https://commons.wikimedia.org/wiki/File:Wooden_path_to_the_beach_(Unsplash).jpg) by Aleksandra Boguslawska, 2014, CC0
- `cliffs.jpg`: [Cliffs to the north of the lighthouse, Cape Meares NWR, 2011](https://commons.wikimedia.org/wiki/File:Cliffs_to_the_north_of_the_lighthouse,_Cape_Meares_NWR,_2011.jpg) by DimiTalen, 2011, CC0
- `dunes.jpg`: [Dunes and beach grass under a blue sky, Province Lands, Provincetown, Massachusetts](https://commons.wikimedia.org/wiki/File:Dunes_and_beach_grass_under_a_blue_sky,_Province_Lands,_Provincetown,_Massachusetts.jpg) by Z3lvs, 2023, CC0
- `sea-stack.jpg`: [Cannon beach, United states. (Unsplash)](https://commons.wikimedia.org/wiki/File:Cannon_beach,_United_states._(Unsplash).jpg) by Caleb Jones, 2016, CC0 (two tiny figures cropped away)

## Photographs in the Photos and Notes windows (v5, R10)
Photographs from Wikimedia Commons, cropped square and scaled down, in `public/studio/library/` (`note.jpg`: the whole picture). All are given there
as [CC0 1.0](https://creativecommons.org/publicdomain/zero/1.0/); those named "(Unsplash)" were published on Unsplash while its pictures were CC0
(before June 2017). No credit is required.

- `berries.jpg`: [Fruit Platter (Unsplash)](https://commons.wikimedia.org/wiki/File:Fruit_Platter_(Unsplash).jpg) by Cecilia Par
- `blossom.jpg`: [Budding fiery flowers (Unsplash)](https://commons.wikimedia.org/wiki/File:Budding_fiery_flowers_(Unsplash).jpg) by Kelly Sikkema
- `boat.jpg`: [Stahlbrode, Sundhagen, Germany (Unsplash)](https://commons.wikimedia.org/wiki/File:Stahlbrode,_Sundhagen,_Germany_(Unsplash).jpg) by Taduuda
- `canoe.jpg`: [Kayak on a mountain lake (Unsplash)](https://commons.wikimedia.org/wiki/File:Kayak_on_a_mountain_lake_(Unsplash).jpg) by Nitish Meena
- `canopy.jpg`: [Autumn forest canopy (Unsplash)](https://commons.wikimedia.org/wiki/File:Autumn_forest_canopy_(Unsplash).jpg) by Andrew Preble
- `clouds.jpg`: [Clouds mirrored in a mountain lake (Unsplash)](https://commons.wikimedia.org/wiki/File:Clouds_mirrored_in_a_mountain_lake_(Unsplash).jpg) by Ales Krivec
- `cocoa.jpg`: [Coffee and cookies (Unsplash)](https://commons.wikimedia.org/wiki/File:Coffee_and_cookies_(Unsplash).jpg) by PICSELI
- `cortado.jpg`: [Moon coffee (Unsplash)](https://commons.wikimedia.org/wiki/File:Moon_coffee_(Unsplash).jpg) by Lizzie
- `cup.jpg`: [Blue coffee cup (Unsplash)](https://commons.wikimedia.org/wiki/File:Blue_coffee_cup_(Unsplash).jpg) by rawpixel.com
- `dahlias.jpg`: [Flowers - 2 (Unsplash)](https://commons.wikimedia.org/wiki/File:Flowers_-_2_(Unsplash).jpg) by Maarten Deckers
- `evening.jpg`: [Orange Atlantic City waters (Unsplash)](https://commons.wikimedia.org/wiki/File:Orange_Atlantic_City_waters_(Unsplash).jpg) by Kevin Rajaram
- `falls.jpg`: [Waterfall in autumn (Unsplash)](https://commons.wikimedia.org/wiki/File:Waterfall_in_autumn_(Unsplash).jpg) by Scott Webb
- `gerbera.jpg`: [Flowers - 1 (Unsplash)](https://commons.wikimedia.org/wiki/File:Flowers_-_1_(Unsplash).jpg) by Maarten Deckers
- `glacier.jpg`: [Kayaks on a mountain lake (Unsplash)](https://commons.wikimedia.org/wiki/File:Kayaks_on_a_mountain_lake_(Unsplash).jpg) by Matheus Bandoch
- `harbour.jpg`: [Rebecca Georgia 2017-05-28 (Unsplash)](https://commons.wikimedia.org/wiki/File:Rebecca_Georgia_2017-05-28_(Unsplash).jpg) by Rebecca Georgia
- `kayaks.jpg`: [Red kayaks on a mountain lake (Unsplash)](https://commons.wikimedia.org/wiki/File:Red_kayaks_on_a_mountain_lake_(Unsplash).jpg) by Faye Cornish
- `lake.jpg`: [Mountain lake (Unsplash)](https://commons.wikimedia.org/wiki/File:Mountain_lake_(Unsplash).jpg) by Aleksandra Boguslawska
- `lane.jpg`: [Quaint City Streets (Unsplash)](https://commons.wikimedia.org/wiki/File:Quaint_City_Streets_(Unsplash).jpg) by Eduardo Arcos
- `latte.jpg`: [Coffee and recipe on a table (Unsplash)](https://commons.wikimedia.org/wiki/File:Coffee_and_recipe_on_a_table_(Unsplash).jpg) by Brigitte Tohm
- `masts.jpg`: [Palms+sailships](https://commons.wikimedia.org/wiki/File:Palms%2Bsailships.jpg) by Caroline
- `mist.jpg`: [Early morning in autumn forest (Unsplash)](https://commons.wikimedia.org/wiki/File:Early_morning_in_autumn_forest_(Unsplash).jpg) by Artem Sapegin
- `pancakes.jpg`: [Pancakes with Berries (Unsplash)](https://commons.wikimedia.org/wiki/File:Pancakes_with_Berries_(Unsplash).jpg) by Herson Rodriguez
- `poppies.jpg`, `note.jpg`: [Good morning Flowers (Unsplash)](https://commons.wikimedia.org/wiki/File:Good_morning_Flowers_(Unsplash).jpg) by Mehmet Kürşat Değer
- `salad.jpg`: [Brooke Lark 2017-03-27 (Unsplash)](https://commons.wikimedia.org/wiki/File:Brooke_Lark_2017-03-27_(Unsplash).jpg) by Brooke Lark
- `shore.jpg`: [Mountains by the lake (Unsplash)](https://commons.wikimedia.org/wiki/File:Mountains_by_the_lake_(Unsplash).jpg) by Georgia Dixon
- `street.jpg`: [City of bricks (Unsplash)](https://commons.wikimedia.org/wiki/File:City_of_bricks_(Unsplash).jpg) by Daryan Shamkhali
- `treetops.jpg`: [Beautiful autumn forest (Unsplash)](https://commons.wikimedia.org/wiki/File:Beautiful_autumn_forest_(Unsplash).jpg) by Layne Lawson
- `woods.jpg`: [Autumn forest on a slope (Unsplash)](https://commons.wikimedia.org/wiki/File:Autumn_forest_on_a_slope_(Unsplash).jpg) by Anthony Gotter
