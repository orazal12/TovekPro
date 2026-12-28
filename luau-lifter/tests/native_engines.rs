use base64::prelude::*;
use std::{fs, process::Command};

const CODE: &[u8] = include_bytes!("fixtures/upvalue_analysis_nested_g0.luaubc");

#[test]
fn both_engines_read_raw_wrapped_and_utf16_files_and_report_empty_inputs() {
    let root = std::env::temp_dir().join(format!("tovekpro-native-{}", std::process::id()));
    let input = root.join("in");
    fs::create_dir_all(&input).unwrap();
    let wrapper = format!("-- test export\r\n{}\r\n", BASE64_STANDARD.encode(CODE));
    let wide: Vec<_> = [0xfeff]
        .into_iter()
        .chain(wrapper.encode_utf16())
        .flat_map(u16::to_le_bytes)
        .collect();
    fs::write(input.join("Raw.bin"), CODE).unwrap();
    fs::write(input.join("Wrapped.lua"), &wrapper).unwrap();
    fs::write(input.join("Wide.luauc"), wide).unwrap();
    fs::write(input.join("Code.LUAC"), CODE).unwrap();
    let empty = root.join("empty");
    fs::create_dir_all(&empty).unwrap();

    for (name, prefix) in [("classic", &[][..]), ("v3", &["v3"][..])] {
        let command = || {
            let mut c = Command::new(env!("CARGO_BIN_EXE_luau-lifter"));
            c.args(prefix);
            c
        };
        let output = root.join(name);
        let status = command()
            .arg("decompile-folder")
            .arg(&input)
            .arg(&output)
            .args(["--pro", "--key", "1", "-t", "1"])
            .status()
            .unwrap();
        assert!(status.success());
        for stem in ["Raw", "Wrapped", "Wide", "Code"] {
            assert!(
                !fs::read(output.join(format!("{stem}.luau")))
                    .unwrap()
                    .is_empty()
            );
        }
        let single = root.join(format!("{name}.luau"));
        let status = command()
            .arg(input.join("Wide.luauc"))
            .args(["--pro", "-o"])
            .arg(&single)
            .status()
            .unwrap();
        assert!(status.success());
        assert!(!fs::read(single).unwrap().is_empty());
        let status = command()
            .arg("decompile-folder")
            .arg(&empty)
            .arg(root.join(format!("empty-{name}")))
            .status()
            .unwrap();
        assert_eq!(status.code(), Some(1));
    }
    fs::remove_dir_all(root).unwrap();
}
