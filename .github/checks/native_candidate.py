from pathlib import Path
from subprocess import run
from tempfile import TemporaryDirectory
import sys


def fixture(root):
    def read(name):
        return (root / 'Sources' / name).read_text(encoding='utf8')

    model = read('Model.swift')
    types = model[model.index('struct Draw:'):model.index('struct CondFilter:')]
    feed = read('Data/LiveFeed.swift')
    return '\n'.join(['import Foundation', types, read('Data/HistoryIndex.swift'),
                      read('Data/LocalPassword.swift'), read('Data/LocalProfile.swift'),
                      read('Data/PresentedHits.swift'), feed,
                      Path(__file__).with_name('candidate_checks.swift').read_text(encoding='utf8')])


if __name__ == '__main__':
    if sys.platform != 'darwin':
        raise SystemExit('Requires macOS and Xcode; no native tests executed')
    with TemporaryDirectory() as work:
        folder = Path(work)
        source = folder / 'Candidate.swift'
        source.write_text(fixture(Path(sys.argv[1])), encoding='utf8')
        binary = folder / 'verify'
        run(['xcrun', 'swiftc', '-O', '-parse-as-library', str(source), '-o', str(binary)], check=True)
        run([str(binary), work], check=True)
