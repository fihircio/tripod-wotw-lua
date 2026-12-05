#!/usr/bin/env bash
# Roblox identifier lint.
#
# The Luau parser cannot know that Enum.Material.Dirt is not a thing, so a typo in
# an enum name survives every other gate and only fails at runtime -- inside a loop,
# in Play, on the user's machine. This checks the enum members the code actually uses
# against the names Roblox really has.
set -uo pipefail
cd "$(dirname "$0")/.." || exit 1

MATERIALS="Plastic SmoothPlastic Neon Wood WoodPlanks Marble Slate Concrete Granite Brick Pebble Cobblestone Rock Sandstone Basalt CrackedLava Limestone Pavement CorrodedMetal DiamondPlate Foil Metal Grass LeafyGrass Sand Fabric Snow Mud Ground Asphalt Salt Ice Glacier Glass ForceField Air Water"

fail=0
while IFS= read -r line; do
  file=${line%%:*}
  member=${line##*Enum.Material.}
  member=${member%%[^A-Za-z]*}
  case " $MATERIALS " in
    *" $member "*) ;;
    *)
      echo "BAD ENUM  $file: Enum.Material.$member does not exist"
      fail=1
      ;;
  esac
done < <(grep -rno 'Enum\.Material\.[A-Za-z_]*' src || true)

if [ "$fail" -eq 0 ]; then
  echo "enum names ok"
fi
exit "$fail"
