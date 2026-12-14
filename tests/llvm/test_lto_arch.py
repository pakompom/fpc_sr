"""Native Darwin/AArch64 LLVM architecture and mixed-unit LTO regression.

Use an LLVM-enabled FPC and its matching RTL. The RTL may contain native
objects or LTO bitcode. Requires Apple clang and an LSE-capable machine.
"""
import argparse
import json
from pathlib import Path
import subprocess


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--compiler', type=Path, required=True)
    parser.add_argument('--rtl', type=Path, required=True)
    parser.add_argument('--work', type=Path, required=True)
    args = parser.parse_args()
    work = args.work.resolve()
    work.mkdir(parents=True, exist_ok=True)
    source = Path(__file__).resolve().parent
    sdk = subprocess.check_output(['xcrun', '--show-sdk-path'], text=True).strip()
    common = [str(args.compiler.resolve()), '-n', '-O2', '-Clv17.0',
              '-Aclang-llvm-darwin', '-a', '-Fu' + str(args.rtl.resolve()),
              '-XR' + sdk]

    def compile_step(directory, label, options):
        command = common + ['-FU' + str(directory), '-FE' + str(directory)] + options
        (directory / (label + '-command.json')).write_text(json.dumps(command, indent=2))
        result = subprocess.run(command, cwd=directory, text=True,
                                stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
        (directory / (label + '.log')).write_text(result.stdout)
        if result.returncode:
            raise RuntimeError(result.stdout)

    def check(directory, options, unit_cpu, caller_cpu, unit_features, caller_features):
        directory.mkdir(exist_ok=True)
        compile_step(directory, 'unit', options + unit_cpu + [str(source / 'ltoarchops.pas')])
        compile_step(directory, 'program', options + [caller_cpu,
                     '-Fu' + str(directory), str(source / 'ltoarch.pas')])
        unit_ir = (directory / 'ltoarchops.ll').read_text()
        program_ir = (directory / 'ltoarch.ll').read_text()
        definitions = [line for line in unit_ir.splitlines() if line.startswith('define ')]
        assert definitions and all(f'"target-features"="{unit_features}"' in line for line in definitions)
        definitions = [line for line in program_ir.splitlines() if line.startswith('define ')]
        assert definitions and all(f'"target-features"="{caller_features}"' in line for line in definitions)
        for ir in (unit_ir, program_ir):
            assert not any('"target-features"' in line for line in ir.splitlines()
                           if line.startswith('declare '))
        output = subprocess.check_output([str(directory / 'ltoarch')], text=True)
        assert output == 'OK\n', repr(output)
        print(directory.name + ': passed')

    for mode, options in [('native', []), ('lto', ['-Clflto'])]:
        # The caller cannot supply LSE to the assembler routine in the unit.
        check(work / mode, options, [], '-CpARMV8', '+v8.4a', '+v8a')
        check(work / (mode + '-signed'), options + ['-dCHECK_CPU_FLAGS'],
              ['-CpARMV8+LSE-AES'], '-CpARMV8.1-A-LSE', '+v8a,+lse,-aes', '+v8.1a,-lse')


if __name__ == '__main__':
    main()
