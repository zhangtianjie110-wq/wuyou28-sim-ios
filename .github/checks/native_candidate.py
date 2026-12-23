from pathlib import Path
from shutil import copyfile
from subprocess import run
from tempfile import TemporaryDirectory
import sys


def fixture(root):
    def read(name):
        return (root / 'Sources' / name).read_text(encoding='utf8')

    # 这里拼的是普通类，去掉只对 @Observable 有意义的标注
    model = read('Model.swift').replace('@ObservationIgnored ', '')
    types = model[model.index('struct Draw:'):model.index('enum Sheet:')]
    conditions = read('Conditions.swift')
    logic = conditions[conditions.index('struct Condition:'):conditions.index('struct ConditionsView:')]
    cache = model[model.index('    private var history ='):model.index('    private var clock:')]
    stats = model[model.index('    func summary('):model.index('    func analyse(')]
    tails = model[model.index('    /// 100 个尾数条件'):model.index('    /// 出现记录：当前遗漏')]
    feed = read('Data/LiveFeed.swift')
    return '\n'.join(['import Foundation', types, read('Data/HistoryIndex.swift'), read('Data/DrawReel.swift'),
                      read('Data/LocalPassword.swift'), read('Data/MessageBox.swift'), read('Data/LocalProfile.swift'),
                      read('Data/PresentedHits.swift'), read('Data/WebAccount.swift'), feed, logic,
                      'final class Model {', cache, stats, tails,
                      'var condCache = [String: [Condition]](), draws = [Draw]()',
                      'var starred = [String]() { didSet { favoriteRevision += 1 } }',
                      'var favoriteRevision = 0, condKind = 0, condFirst: Int?, condDir = -1',
                      'var condQuery = "", condSearching = false, condTail = false, condFav = false, filter: CondFilter?',
                      'func append(_ values: Data) { history.append(values) }', '}',
                      Path(__file__).with_name('candidate_checks.swift').read_text(encoding='utf8')])


if __name__ == '__main__':
    if sys.platform != 'darwin':
        raise SystemExit('Requires macOS and Xcode; no native tests executed')
    with TemporaryDirectory() as work:
        folder = Path(work)
        source = folder / 'Candidate.swift'
        source.write_text(fixture(Path(sys.argv[1])), encoding='utf8')
        binary = folder / 'verify'
        copyfile(Path(sys.argv[1]) / 'Resources' / 'ConditionIDs.txt', folder / 'ConditionIDs.txt')
        run(['xcrun', 'swiftc', '-O', '-parse-as-library', str(source), '-o', str(binary)], check=True)
        run([str(binary), work], check=True)
