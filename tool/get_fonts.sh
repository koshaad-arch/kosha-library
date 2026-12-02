#!/bin/bash
# Downloads the template fonts for the share-image preview test.
mkdir -p tool/fonts && cd tool/fonts
base=https://github.com/google/fonts/raw/main/ofl
get() { curl -sfL -o "$1" "$base/$2" && echo "font ok $1" || echo "font FAILED $1"; }
get Caveat.ttf 'caveat/Caveat%5Bwght%5D.ttf'
get PlayfairDisplay.ttf 'playfairdisplay/PlayfairDisplay%5Bwght%5D.ttf'
get PlayfairDisplay-Italic.ttf 'playfairdisplay/PlayfairDisplay-Italic%5Bwght%5D.ttf'
get DMSerifDisplay.ttf 'dmserifdisplay/DMSerifDisplay-Regular.ttf'
get DMSerifDisplay-Italic.ttf 'dmserifdisplay/DMSerifDisplay-Italic.ttf'
get Inter.ttf 'inter/Inter%5Bopsz,wght%5D.ttf'
get Fraunces.ttf 'fraunces/Fraunces%5BSOFT,WONK,opsz,wght%5D.ttf'
get NotoEmoji.ttf 'notoemoji/NotoEmoji%5Bwght%5D.ttf'
get Montserrat.ttf 'montserrat/Montserrat%5Bwght%5D.ttf'
