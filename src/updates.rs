//! A user-initiated release check. No background polling or automatic execution.
use anyhow::{ensure, Context, Result};
use serde::{Deserialize, Serialize};
use std::{io::Read, time::Duration};

#[derive(Deserialize)]
struct Release {
    tag_name: String,
    draft: bool,
    prerelease: bool,
    assets: Vec<Asset>,
}
#[derive(Deserialize)]
struct Asset {
    name: String,
}
#[derive(Serialize)]
struct Report {
    installed: String,
    latest: Option<String>,
    newer: bool,
    release_page: Option<String>,
    artifact: Option<String>,
}

fn version(s: &str) -> Option<[u64; 3]> {
    let parts: Vec<_> = s.split('.').collect();
    if parts.len() != 3
        || parts.iter().any(|p| {
            p.is_empty()
                || !p.bytes().all(|b| b.is_ascii_digit())
                || (p.len() > 1 && p.starts_with('0'))
        })
    {
        return None;
    }
    Some([
        parts[0].parse().ok()?,
        parts[1].parse().ok()?,
        parts[2].parse().ok()?,
    ])
}

fn select(releases: &[Release], installed: &str, arch: &str) -> Result<Report> {
    let current = version(installed).context("expected a stable installed version")?;
    let mut report = Report {
        installed: installed.into(),
        latest: None,
        newer: false,
        release_page: None,
        artifact: None,
    };
    for r in releases.iter().filter(|r| !r.draft && !r.prerelease) {
        let tag = r.tag_name.strip_prefix('v').unwrap_or(&r.tag_name);
        let Some(candidate) = version(tag) else {
            continue;
        };
        if report
            .latest
            .as_deref()
            .and_then(version)
            .is_some_and(|v| v >= candidate)
        {
            continue;
        }
        let stem = format!("fast-transcript-{tag}-macos-{arch}");
        let Some(artifact) = ["dmg", "zip"]
            .iter()
            .map(|ext| format!("{stem}.{ext}"))
            .find(|file| {
                r.assets.iter().any(|a| &a.name == file)
                    && r.assets.iter().any(|a| a.name == format!("{file}.sha256"))
            })
        else {
            continue;
        };
        report.latest = Some(tag.into());
        report.newer = candidate > current;
        report.artifact = Some(artifact);
        report.release_page = Some(format!(
            "https://github.com/brenorb/fast-transcript/releases/tag/{}",
            r.tag_name
        ));
    }
    Ok(report)
}

pub(crate) fn run(json: bool) -> Result<String> {
    let response = reqwest::blocking::Client::builder()
        .timeout(Duration::from_secs(15))
        .user_agent("Fast-Transcript-Update-Check")
        .build()?
        .get("https://api.github.com/repos/brenorb/fast-transcript/releases?per_page=30")
        .send()
        .context("could not reach GitHub releases")?
        .error_for_status()?;
    let mut bytes = Vec::new();
    response.take(4_194_305).read_to_end(&mut bytes)?;
    ensure!(bytes.len() <= 4_194_304, "release list too large");
    let releases: Vec<Release> = serde_json::from_slice(&bytes)?;
    let arch = if cfg!(target_arch = "aarch64") {
        "arm64"
    } else {
        std::env::consts::ARCH
    };
    let report = select(&releases, env!("CARGO_PKG_VERSION"), arch)?;
    if json {
        return Ok(serde_json::to_string(&report)? + "\n");
    }
    Ok(match (report.newer, report.release_page, report.artifact) {
        (true, Some(page), Some(name)) => format!("New desktop release · {name}\n{page}\n"),
        (_, Some(_), _) => format!(
            "No newer desktop release found for {arch}. Installed {}.\n",
            report.installed
        ),
        _ => format!(
            "No matching desktop package in recent releases for {arch}. Installed {}.\n",
            report.installed
        ),
    })
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn desktop_updates_require_a_stable_matching_package_and_checksum() {
        fn release(tag: &str, file: &str) -> Release {
            Release {
                tag_name: tag.into(),
                prerelease: false,
                draft: false,
                assets: vec![
                    Asset { name: file.into() },
                    Asset {
                        name: format!("{file}.sha256"),
                    },
                ],
            }
        }
        let mut draft = release("v4.0.0", "fast-transcript-4.0.0-macos-arm64.zip");
        draft.draft = true;
        let mut unchecked = release("v5.0.0", "fast-transcript-5.0.0-macos-arm64.dmg");
        unchecked.assets.pop();
        let list = [
            release("v1.10.0", "fast-transcript-1.10.0-macos-arm64.zip"),
            release("v1.9.0", "fast-transcript-1.9.0-macos-arm64.dmg"),
            release("v3.0.0", "fast-transcript-3.0.0-macos-arm64-developer.zip"),
            release("v7.0.0/evil", "fast-transcript-7.0.0/evil-macos-arm64.zip"),
            draft,
            unchecked,
        ];
        let result = select(&list, "1.9.0", "arm64").unwrap();
        assert!(result.newer);
        assert_eq!(result.latest.as_deref(), Some("1.10.0"));
        assert_eq!(
            result.release_page.unwrap(),
            "https://github.com/brenorb/fast-transcript/releases/tag/v1.10.0"
        );
        assert!(!select(&list, "1.10.0", "arm64").unwrap().newer);
        assert!(select(&list, "1.9.0", "x86_64").unwrap().latest.is_none());
    }
}
