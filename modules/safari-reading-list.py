import plistlib
import subprocess
import sys
from pathlib import Path
from urllib.parse import urlparse


def entries(path):
    with path.open("rb") as file:
        bookmarks = plistlib.load(file)

    reading_list = next(
        child
        for child in bookmarks["Children"]
        if child.get("Title") == "com.apple.ReadingList"
    )

    result = []
    for item in reading_list["Children"]:
        url = item.get("URLString")
        if not url:
            continue
        title = (item.get("URIDictionary") or {}).get("title") or url
        result.append((" ".join(title.split()), urlparse(url).hostname or "", url))
    return result


def choose(items, query):
    rows = "\n".join(
        f"{index}\t{title}\t{host}\t{url}"
        for index, (title, host, url) in enumerate(items)
    )
    result = subprocess.run(
        [
            "fzf",
            "--delimiter=\t",
            "--with-nth=2..",
            "--nth=2..",
            "--no-multi",
            "--prompt=Reading List> ",
            f"--query={query}",
        ],
        input=rows,
        text=True,
        capture_output=True,
        check=False,
    )
    if result.returncode in (1, 130):
        return None
    result.check_returncode()
    return items[int(result.stdout.split("\t", 1)[0])][2]


def main():
    path = Path.home() / "Library/Safari/Bookmarks.plist"
    try:
        items = entries(path)
    except (OSError, KeyError, StopIteration, plistlib.InvalidFileException) as error:
        print(f"reading-list: cannot read {path}: {error}", file=sys.stderr)
        return 1

    url = choose(items, " ".join(sys.argv[1:]))
    if url:
        subprocess.run(["/usr/bin/open", url], check=True)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
