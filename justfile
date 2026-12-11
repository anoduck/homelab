# at the top of the justfile

default:
    @just --list

# Regenerate README.md from the Quartz homepage

readme:
    awk 'NR==1 && /^---$/ {f=1; next} f==1 && /^---$/ {f=2; next} f != 1' content/index.md > README.md

links:
    awk -v p="$PWD/" 'BEGIN{n=length(p)}{s=$0;o="";while((i=index(s,p))>0){o=o substr(s,1,i-1) "content/";s=substr(s,i+n)}print o s}' README.md | sponge README.md

# Build README, then commit & push everything the way Quartz expects
sync: readme links
    git add README.md
    npx quartz sync

push:
    npx quartz sync
