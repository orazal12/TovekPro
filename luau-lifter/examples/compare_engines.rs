//! Compare both engines in one process. Use scripts/compare_engines.py to drive it.
use std::{hint::black_box, path::PathBuf, time::Instant};

#[global_allocator]
static ALLOC: mimalloc::MiMalloc = mimalloc::MiMalloc;

fn main() {
    luau_lifter::configure_thread_pool(1).unwrap();
    luau_lifter::with_decompile_stack(compare);
}

fn compare() {
    let mut args = std::env::args_os().skip(1);
    let rounds: usize = args
        .next()
        .expect("rounds")
        .to_str()
        .unwrap()
        .parse()
        .unwrap();
    assert!(rounds > 0);
    let classic = luau_lifter::DecompileOptions::pro();
    let engines = [
        luau_lifter::NativeEngine::Classic,
        luau_lifter::NativeEngine::V3,
    ];
    tovek_v3::stay_on_one_thread();
    for file in args.map(PathBuf::from) {
        let bytes = std::fs::read(&file).unwrap();
        let name = file.file_stem().unwrap().to_str().unwrap();
        let run = |engine: usize| engines[engine].source(&bytes, 1, Some(name), classic);
        let reference = [run(0).unwrap(), run(1).unwrap()];
        let mut times = [Vec::new(), Vec::new()];
        for round in 0..rounds + 3 {
            for engine in [round % 2, 1 - round % 2] {
                let start = Instant::now();
                let source = black_box(run(engine).unwrap());
                let elapsed = start.elapsed().as_nanos();
                assert_eq!(
                    source, reference[engine],
                    "non-deterministic source: {name}"
                );
                if round >= 3 {
                    times[engine].push(elapsed);
                }
            }
        }
        for (kind, mut samples) in ["classic", "v3"].into_iter().zip(times) {
            samples.sort_unstable();
            println!(
                "{name} {kind} {} {}",
                samples[rounds / 2],
                samples[(95 * rounds).div_ceil(100) - 1]
            );
        }
    }
}
