use std::process::Command;

#[test]
fn startup_initializes_each_backend_without_printing_execution_results() {
    for backend in ["revm", "ethrex"] {
        let output = Command::new(env!("CARGO_BIN_EXE_revm_runner"))
            .args(["--bytecode", "00", "--evm", backend, "--internal-runs", "2"])
            .arg("--measure-startup")
            .output()
            .unwrap();
        assert!(output.status.success(), "{backend}: {output:?}");
        assert!(output.stdout.is_empty(), "{backend}: {output:?}");
    }
}

#[test]
fn startup_still_checks_the_backend_and_bytecode() {
    for (backend, code) in [("unknown", "00"), ("revm", "xx")] {
        let output = Command::new(env!("CARGO_BIN_EXE_revm_runner"))
            .args(["--bytecode", code, "--evm", backend, "--measure-startup"])
            .output()
            .unwrap();
        assert!(!output.status.success(), "{output:?}");
        assert!(!output.stderr.is_empty());
    }
}
