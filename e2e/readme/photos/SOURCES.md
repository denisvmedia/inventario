# README item photos

`e2e/readme-screenshots.mjs` puts these photos on the seeded items that the
README screenshots show, so that each item card shows the item it names. The
seed's own photos (`go/debug/seeddata/_files/`) show rooms and stay as they
are for the tests.

Every photo is in the public domain or under CC0, so it needs no attribution
and carries no conditions. The authors are named here anyway. Each file is the
Wikimedia Commons original, cropped to 4:3 and saved at 800 by 600 pixels.

| File | Item | Wikimedia Commons file | Author | License |
| --- | --- | --- | --- | --- |
| `bicycle.jpg` | Bicycle | [White bicycle (Unsplash).jpg](https://commons.wikimedia.org/wiki/File:White_bicycle_(Unsplash).jpg) | Natasza Remesz | CC0 |
| `bookshelf-set.jpg` | Bookshelf Set | [Uppsala Library (Unsplash).jpg](https://commons.wikimedia.org/wiki/File:Uppsala_Library_(Unsplash).jpg) | Aleksi Tappura | CC0 |
| `camera-lens.jpg` | Camera Lens | [Mountain lake in camera lens (Unsplash).jpg](https://commons.wikimedia.org/wiki/File:Mountain_lake_in_camera_lens_(Unsplash).jpg) | Paul Skorupskas | CC0 |
| `camping-equipment.jpg` | Camping Equipment | [A tent in the snow at Stevens Pass (Unsplash).jpg](https://commons.wikimedia.org/wiki/File:A_tent_in_the_snow_at_Stevens_Pass_(Unsplash).jpg) | frigid | CC0 |
| `coffee-table.jpg` | Coffee Table | [Coffee tables in front of a comfy sofa (Unsplash).jpg](https://commons.wikimedia.org/wiki/File:Coffee_tables_in_front_of_a_comfy_sofa_(Unsplash).jpg) | Sophia Baboolal | CC0 |
| `desk-chair.jpg` | Desk Chair | [Desktop after work (Unsplash).jpg](https://commons.wikimedia.org/wiki/File:Desktop_after_work_(Unsplash).jpg) | Luca Bravo | CC0 |
| `desktop-pc.jpg` | Desktop PC | [Desktop purple neon light (Unsplash).jpg](https://commons.wikimedia.org/wiki/File:Desktop_purple_neon_light_(Unsplash).jpg) | Redd Angelo | CC0 |
| `dishwasher.jpg` | Dishwasher | [Countertop dishwasher 7882.JPG](https://commons.wikimedia.org/wiki/File:Countertop_dishwasher_7882.JPG) | Myke2020 | Public domain |
| `ergonomic-chair.jpg` | Ergonomic Chair | [Old table in a messy room (Unsplash).jpg](https://commons.wikimedia.org/wiki/File:Old_table_in_a_messy_room_(Unsplash).jpg) | Eric Parks | CC0 |
| `game-console.jpg` | Game Console | [Sony-PlayStation-3-2001A-wController-L.jpg](https://commons.wikimedia.org/wiki/File:Sony-PlayStation-3-2001A-wController-L.jpg) | Evan-Amos | Public domain |
| `headphones.jpg` | The photo scanned in the Fill with AI screenshot | [Grado Headphones SR80e (Unsplash).jpg](https://commons.wikimedia.org/wiki/File:Grado_Headphones_SR80e_(Unsplash).jpg) | Michael Mroczek | CC0 |

To replace a photo, pick a CC0 or public-domain image on Wikimedia Commons
(its file page states the license), crop it to 4:3, and save it here under the
same name at 800 by 600 pixels and JPEG quality 80, for example:

```sh
magick original.jpg -auto-orient -resize '800x600^' -gravity center \
  -extent 800x600 -strip -interlace JPEG -quality 80 e2e/readme/photos/bicycle.jpg
```

Then update its row and run the script again. Hotlinking is not an option: the
script uploads these files to a local server.
