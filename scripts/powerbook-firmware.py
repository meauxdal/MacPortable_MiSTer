"""Prepare MacPortable MiSTer boot slots from local firmware originals."""

import argparse
import hashlib
from pathlib import Path


# The three legacy slots remain raw images. Boot 3 is contiguous, with each
# system ROM immediately followed by its matching PMU in board-family order.
IMAGES = {
    "96CA3846": (0x40000, "79b468b33fc53f11e87e2e4b195aac981bf0c0a6"),
    "96645F9C": (0x40000, "7f3acf40b1f63612de2314a2e9fcfeafca0711fc"),
    "PMU v1": (0x1800, "29d2fca7426c31f2b9334832ed3d257974a61bb1"),
    "420DBFF3": (0x100000, "7a8ee468d16e64f2ad10cb8d1a45e6f07cc9e212"),
    "PMU v2": (0x1800, "7c096324763cfc8d2024893b3e8493b7729b3a92"),
    "E33B2724": (0x100000, "c0510682ae6d973652d7e17f3c3b27629c47afac"),
    "PMU v3": (0x1800, "fc312cbfd407c6f0248c6463910e41ad6b5b0daa"),
}
SLOTS = {
    "0": ("96CA3846",),
    "1": ("96645F9C",),
    "2": ("PMU v1",),
    "3": ("420DBFF3", "PMU v2", "E33B2724", "PMU v3"),
}


def find_images(source, names):
    expected = {IMAGES[name]: name for name in names}
    sizes = {size for size, _ in expected}
    found = {}
    for path in source.rglob("*"):
        if path.is_file() and path.stat().st_size in sizes:
            image = path.read_bytes()
            name = expected.get((len(image), hashlib.sha1(image).hexdigest()))
            if name:
                found[name] = image
                if found.keys() == names:
                    break
    return found


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("source", type=Path, help="directory containing the original ROMs")
    parser.add_argument("output", type=Path, help="existing local output directory")
    parser.add_argument("--slot", action="append", choices=SLOTS, help="require one slot (repeatable)")
    parser.add_argument("--jaws-only", action="store_true", help="build slot 3 without Niagara")
    args = parser.parse_args()
    slots = {slot: SLOTS[slot] for slot in (args.slot or SLOTS)}
    if args.jaws_only:
        if "3" not in slots:
            parser.error("--jaws-only requires slot 3")
        slots["3"] = slots["3"][:2]

    try:
        if not args.source.is_dir() or not args.output.is_dir():
            raise ValueError("Source and output must be existing directories")
        images = find_images(args.source, {name for names in slots.values() for name in names})
        if "3" in slots and not all(name in images for name in slots["3"][2:]):
            slots["3"] = slots["3"][:2]
        missing = {name for names in slots.values() for name in names if name not in images}
        if args.slot and missing:
            raise ValueError("Missing verified firmware: " + ", ".join(sorted(missing)))
        slots = {slot: names for slot, names in slots.items() if all(name in images for name in names)}
        if not slots:
            raise ValueError("No complete boot slot found in the source directory")
        paths = {slot: args.output / f"boot{slot}.rom" for slot in slots}
        for path in paths.values():
            if path.exists():
                raise FileExistsError(f"Output already exists: {path}")
        for slot, names in slots.items():
            with paths[slot].open("xb") as output:
                for name in names:
                    output.write(images[name])
            print(f"{paths[slot].name}: {', '.join(names)}")
    except (OSError, ValueError) as error:
        parser.exit(1, f"{error}\n")


if __name__ == "__main__":
    main()
