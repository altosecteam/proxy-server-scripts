# proxy-server-scripts (public)

[altosecteam/proxy-server-scripts](https://github.com/altosecteam/proxy-server-scripts) 에 **`windows/` 폴더만** 루트에 맞게 푸시하면 된다 (별도 `install.ps1` 없음).

- `windows/bootstrap-new-windows-runner.ps1` — 신규 러너 (`irm … | iex` 한 줄)
- `windows/update-deploy-domain.ps1` — FQDN 갱신 (다른 raw URL 한 줄)

앱 레포 `scripts/windows/` 와 내용을 맞출 것.

기본 브랜치가 `main` 이 아니면 README(메인 레포)의 raw URL 도 함께 수정한다.
