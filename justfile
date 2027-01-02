# at the top of the justfile

default:
    @just --list

# Regenerate README.md from the Quartz homepage

readme:
    awk 'NR==1 && /^---$/ {f=1; next} f==1 && /^---$/ {f=2; next} f != 1' content/index.md \
      | sed -E 's|<img src="|&content/|g; s|<img src="content/content/|<img src="content/|g; s|<img src="content//|<img src="/|g; s|<img src="content/([[:alpha:]][[:alnum:]+.-]*:)|<img src="\1|g' > README.md

# Build README, then commit & push everything the way Quartz expects
sync: readme
    git add README.md
    npx quartz sync

push:
    npx quartz sync
