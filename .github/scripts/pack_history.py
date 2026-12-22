"""把线上的开奖历史打包成 Resources/History.bin，App 第一次打开时只补之后的几期。

用法：python3 .github/scripts/pack_history.py [已经下载好的 draw-history?after=0 的 JSON]
内容是从第 1 期起每期的和值，一期一个字节，原始 deflate 压缩（iOS 的 NSData .zlib）。
"""
import base64
import json
import sys
import zlib
from pathlib import Path
from urllib.request import urlopen

URL = 'https://wuyoujnd28.com/api/public/draw-history?after=0'


def pack(data):
    sums = base64.b64decode(data['sums'], validate=True)
    if data['after'] != 0 or len(sums) != data['last'] or max(sums) > 27:
        raise SystemExit('开奖历史不完整')
    for draw in data['recent']:
        if sums[draw['issue'] - 1] != sum(draw['digits']):
            raise SystemExit(f"第 {draw['issue']} 期对不上")
    engine = zlib.compressobj(9, zlib.DEFLATED, -15, 9)
    packed = engine.compress(sums) + engine.flush()
    if zlib.decompress(packed, -15) != sums:
        raise SystemExit('压缩后还原不一致')
    return packed


if __name__ == '__main__':
    if len(sys.argv) > 1:
        source = json.loads(Path(sys.argv[1]).read_text())
    else:
        with urlopen(URL, timeout=120) as response:
            source = json.load(response)
    target = Path(__file__).resolve().parents[2] / 'Resources' / 'History.bin'
    target.write_bytes(pack(source))
    print(f"到第 {source['last']} 期，{target.stat().st_size} 字节")
