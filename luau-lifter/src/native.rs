//! Dispatch native callers without exposing two incompatible flag layouts.
use crate::{BatchInput, DecompileOptions};

#[derive(Clone, Copy, Debug, Default, Eq, PartialEq)]
pub enum NativeEngine {
    #[default]
    Classic,
    V3,
}

impl NativeEngine {
    pub fn source(
        self,
        bytes: &[u8],
        key: u8,
        script_name: Option<&str>,
        options: DecompileOptions,
    ) -> Result<String, String> {
        match self {
            Self::Classic => {
                crate::try_decompile_bytecode_with_options(bytes, key, script_name, options)
            }
            Self::V3 => tovek_v3::try_decompile_bytecode_with_settings(
                bytes,
                key,
                script_name,
                v3_settings(options),
            ),
        }
    }

    pub fn batch(
        self,
        inputs: &[BatchInput<'_>],
        options: DecompileOptions,
    ) -> Vec<Result<String, String>> {
        match self {
            Self::Classic => crate::decompile_batch_with_options(inputs, options),
            Self::V3 => {
                let items: Vec<_> = inputs
                    .iter()
                    .map(|item| tovek_v3::BatchInput {
                        bytecode: item.bytecode,
                        encode_key: item.encode_key,
                        script_name: item.script_name,
                    })
                    .collect();
                tovek_v3::decompile_batch_with_settings(&items, v3_settings(options))
            }
        }
    }
}

fn v3_settings(options: DecompileOptions) -> tovek_v3::EngineOptions {
    // Only bits 0 through 8 are shared. Classic CLEAN_COMMENTS would disable
    // de-inlining if copied into V3's NO_DEINLINE bit.
    let common =
        tovek_v3::DecompileOptions::from_flag_bits(options.bits() & !crate::CLEAN_COMMENTS)
            .expect("shared Tovek option bits");
    let mut settings = tovek_v3::EngineOptions::from(common);
    settings.clean_comments = options.clean_comments;
    settings
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn pro_keeps_v3_call_recovery() {
        let settings = v3_settings(DecompileOptions::pro());
        assert!(settings.clean_comments);
        assert!(settings.options().compact_style);
        assert!(settings.options().assume_no_nan);
        assert!(settings.options().assume_standard_libraries);
        assert!(!settings.options().no_deinline);
    }
}
