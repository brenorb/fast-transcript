//! Install SDK dependencies once, then launch Python without uv or package indexes.

use crate::model_catalog::ModelRuntime;
use anyhow::{bail, Context, Result};
use directories::ProjectDirs;
use std::collections::hash_map::DefaultHasher;
use std::env;
use std::fs::{self, OpenOptions};
use std::hash::{Hash, Hasher};
use std::path::{Path, PathBuf};
use std::process::{Command, Stdio};

fn dependencies(runtime: ModelRuntime) -> Vec<&'static str> {
    let mut packages = match runtime {
        ModelRuntime::Photon => vec![
            "moondream==2.4.1",
            "kestrel==0.8.1",
            "torch==2.14.0",
            // Photon calls Tokenizer.token_to_id, removed in tokenizers 1.0.
            "tokenizers==0.23.3",
        ],
        ModelRuntime::Phonon => vec![
            "fermion-research==0.2.3",
            "torch==2.14.0",
            "transformers==5.17.0",
            "soundfile==0.14.0",
            "scipy==1.18.1",
            "zstandard==0.25.0",
        ],
        ModelRuntime::Onnx => unreachable!(),
    };
    if runtime == ModelRuntime::Phonon && cfg!(all(target_os = "macos", target_arch = "aarch64")) {
        packages.extend(["mlx==0.32.3", "mlx-audio==0.5.7", "mlx-lm==0.31.3"]);
    }
    packages
}

pub(crate) fn python_binary(runtime: ModelRuntime) -> Result<PathBuf> {
    if let Some(python) = env::var_os("FSCRIPT_PYTHON_BINARY") {
        return Ok(python.into());
    }
    let root = env::var_os("FSCRIPT_RUNTIME_DIR")
        .map(PathBuf::from)
        .unwrap_or_else(|| {
            ProjectDirs::from("", "", "fast-transcript")
                .map(|dirs| dirs.data_local_dir().join("runtimes"))
                .unwrap_or_else(|| PathBuf::from(crate::DEFAULT_DATA_DIR_FALLBACK).join("runtimes"))
        });
    let packages = dependencies(runtime);
    ensure_runtime(&root, &packages, Path::new("uv"))
}

fn ensure_runtime(root: &Path, packages: &[&str], uv: &Path) -> Result<PathBuf> {
    let manifest = format!("python=3.12\n{}\n", packages.join("\n"));
    let mut hash = DefaultHasher::new();
    manifest.hash(&mut hash);
    let directory = root.join(format!("sdk-{:016x}", hash.finish()));
    let python = directory.join(if cfg!(windows) {
        "Scripts/python.exe"
    } else {
        "bin/python"
    });
    let marker = directory.join("fscript-ready.txt");
    let ready =
        || python.is_file() && fs::read_to_string(&marker).ok().as_deref() == Some(&manifest);
    // This path needs no write access to either the runtime or uv's shared cache.
    if ready() {
        return Ok(python);
    }
    fs::create_dir_all(root).with_context(|| format!(
        "cannot create Python runtime in {}; set FSCRIPT_RUNTIME_DIR to a writable persistent directory, or FSCRIPT_PYTHON_BINARY to an existing interpreter with the SDK installed", root.display()
    ))?;
    let lock = OpenOptions::new()
        .create(true)
        .truncate(false)
        .read(true)
        .write(true)
        .open(directory.with_extension("lock"))
        .context("cannot open runtime setup lock; check permissions or set FSCRIPT_RUNTIME_DIR")?;
    lock.lock().context("cannot lock Python runtime setup")?;
    if ready() {
        return Ok(python);
    }
    eprintln!("preparing Python SDK runtime (first use requires network access)...");
    if !python.is_file() {
        let mut command = Command::new(uv);
        command
            .args(["venv", "--python", "3.12", "--allow-existing"])
            .arg(&directory);
        run_setup(&mut command, root, "create Python 3.12 environment")?;
    }
    let mut command = Command::new(uv);
    command
        .args(["pip", "install", "--python"])
        .arg(&python)
        .args(packages);
    run_setup(&mut command, root, "install Python SDK dependencies")?;
    if !python.is_file() {
        bail!("runtime setup completed without a Python interpreter");
    }
    fs::write(&marker, manifest).context("cannot save Python runtime readiness marker")?;
    Ok(python)
}

fn run_setup(command: &mut Command, root: &Path, action: &str) -> Result<()> {
    // Keep the installer away from an unrelated shared cache unless explicitly configured.
    if env::var_os("UV_CACHE_DIR").is_none() {
        command.env("UV_CACHE_DIR", root.join("uv-cache"));
    }
    let output = command.stdin(Stdio::null()).stdout(Stdio::piped()).stderr(Stdio::inherit())
        .output().with_context(|| format!("failed to {action}; install uv or set FSCRIPT_PYTHON_BINARY to a prepared interpreter"))?;
    eprint!("{}", String::from_utf8_lossy(&output.stdout));
    let status = output.status;
    if !status.success() {
        bail!("failed to {action} ({status}); first-time setup requires network access and permission to write {}; retry in an environment with those permissions, or set FSCRIPT_PYTHON_BINARY to an interpreter with the pinned SDK dependencies installed", root.display());
    }
    Ok(())
}

#[cfg(all(test, unix))]
mod tests {
    use super::*;
    use std::os::unix::fs::PermissionsExt;

    fn fake_uv(root: &Path, fail_install: bool) -> PathBuf {
        let path = root.join("uv");
        fs::write(
            &path,
            format!(
                r#"#!/bin/sh
echo "$1" >> "$(dirname "$0")/calls"
if [ "$1" = venv ]; then
    mkdir -p "$5/bin"
    printf '#!/bin/sh\nexit 0\n' > "$5/bin/python"
    chmod +x "$5/bin/python"
elif [ "$1" = pip ]; then
    exit {}
fi
"#,
                if fail_install { 1 } else { 0 }
            ),
        )
        .unwrap();
        fs::set_permissions(&path, fs::Permissions::from_mode(0o755)).unwrap();
        path
    }

    #[test]
    fn prepared_runtime_reuses_python_without_uv_and_new_pins_install_separately() {
        let temp = tempfile::tempdir().unwrap();
        let uv = fake_uv(temp.path(), false);
        let root = temp.path().join("runtimes");
        let python = ensure_runtime(&root, &["sdk==1"], &uv).unwrap();
        assert_eq!(
            fs::read_to_string(temp.path().join("calls")).unwrap(),
            "venv\npip\n"
        );
        assert_eq!(
            ensure_runtime(&root, &["sdk==1"], Path::new("/missing/uv")).unwrap(),
            python
        );
        assert_ne!(ensure_runtime(&root, &["sdk==2"], &uv).unwrap(), python);
    }

    #[test]
    fn simultaneous_first_runs_share_one_setup() {
        let temp = tempfile::tempdir().unwrap();
        let uv = fake_uv(temp.path(), false);
        let root = temp.path().join("runtimes");
        let barrier = std::sync::Arc::new(std::sync::Barrier::new(2));
        let threads = (0..2)
            .map(|_| {
                let root = root.clone();
                let uv = uv.clone();
                let barrier = barrier.clone();
                std::thread::spawn(move || {
                    barrier.wait();
                    ensure_runtime(&root, &["sdk==1"], &uv).unwrap()
                })
            })
            .collect::<Vec<_>>();
        let interpreters = threads
            .into_iter()
            .map(|thread| thread.join().unwrap())
            .collect::<Vec<_>>();
        assert_eq!(interpreters[0], interpreters[1]);
        assert_eq!(
            fs::read_to_string(temp.path().join("calls")).unwrap(),
            "venv\npip\n"
        );
    }

    #[test]
    fn failed_install_is_not_marked_ready_and_can_be_retried() {
        let temp = tempfile::tempdir().unwrap();
        let uv = fake_uv(temp.path(), true);
        let root = temp.path().join("runtimes");
        let error = ensure_runtime(&root, &["sdk==1"], &uv).unwrap_err();
        assert!(error
            .to_string()
            .contains("first-time setup requires network access"));
        fake_uv(temp.path(), false);
        ensure_runtime(&root, &["sdk==1"], &uv).unwrap();
        assert_eq!(
            fs::read_to_string(temp.path().join("calls")).unwrap(),
            "venv\npip\npip\n"
        );
    }
}
