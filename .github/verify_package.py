# [INPUT]: Windows ZIP、便携 EXE 内嵌包、Android APK 和仓库适配资源。
# [OUTPUT]: 逐包检查文件完整性、私有文件和适配规则一致性。
# [POS]: GitHub Actions 上传客户端产物前的公共检查。
# [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
from pathlib import Path, PurePosixPath
import sys
from zipfile import ZipFile


ADAPTERS = Path(__file__).resolve().parents[1] / 'assets' / 'ansi-adapters'
PRIVATE_DIRS = {'.git', '.local', '.dart_tool', 'docs', 'test', 'tests', 'maps'}
PRIVATE_FILES = {'config.ini', 'multi_account.json', 'key.properties', 'local.properties', '.env'}
PRIVATE_SUFFIXES = {'.jks', '.keystore', '.p12', '.pfx', '.key', '.pem', '.log', '.pdb'}


def verify(package: Path) -> None:
    prefix = 'assets' if package.suffix == '.apk' else 'data'
    assets = f'{prefix}/flutter_assets/assets/ansi-adapters/'
    expected = {file.name: file for file in ADAPTERS.glob('*.json')}
    if not expected:
        raise ValueError('Missing adapter sources')
    found = set()
    with ZipFile(package) as archive:
        for entry in archive.infolist():
            name = entry.filename.replace('\\', '/')
            path = PurePosixPath(name.casefold())
            if (path.is_absolute() or '..' in path.parts or PRIVATE_DIRS.intersection(path.parts)
                    or path.name in PRIVATE_FILES or path.suffix in PRIVATE_SUFFIXES):
                raise ValueError(f'Unexpected private file in {package.name}: {name}')
            if entry.is_dir() or not name.startswith(assets):
                continue
            key = name.removeprefix(assets)
            if key not in expected or key in found:
                raise ValueError(f'Unexpected adapter: {name}')
            content = archive.read(entry).decode('utf-8').replace('\r\n', '\n')
            if content != expected[key].read_text(encoding='utf-8'):
                raise ValueError(f'Adapter differs from checkout: {key}')
            found.add(key)
        if missing := expected.keys() - found:
            raise ValueError(f'Missing adapters: {sorted(missing)}')
        if broken := archive.testzip():
            raise ValueError(f'CRC mismatch: {broken}')
        print(f'{package.suffix}: {len(archive.filelist)} entries, {len(found)} adapters verified')


if __name__ == '__main__':
    if not sys.argv[1:]:
        raise SystemExit('Expected at least one package path')
    for argument in sys.argv[1:]:
        verify(Path(argument))
