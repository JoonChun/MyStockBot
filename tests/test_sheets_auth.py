"""시트 자격증명 경로 — 서비스계정 JSON(env) 과 구글 기본 인증(ADC/WIF) 두 가지.

GitHub Actions 크론은 Workload Identity Federation 으로 로그인한다
(google-github-actions/auth 가 GOOGLE_APPLICATION_CREDENTIALS 에 단기 자격증명
설정 파일을 써 준다). 그 경로에는 오래 사는 개인키가 없다.
웹앱·로컬은 지금처럼 GOOGLE_CREDENTIALS_JSON 을 쓴다.
"""
import pytest

import sheets


@pytest.fixture
def no_creds_env(monkeypatch):
    monkeypatch.delenv("GOOGLE_CREDENTIALS_JSON", raising=False)
    monkeypatch.delenv("GOOGLE_APPLICATION_CREDENTIALS", raising=False)


def test_no_credentials_at_all(no_creds_env):
    assert sheets.credentials_available() is False
    with pytest.raises(RuntimeError, match="GOOGLE_CREDENTIALS_JSON"):
        sheets._get_client()


def test_adc_file_counts_as_available(no_creds_env, monkeypatch, tmp_path):
    cfg = tmp_path / "gha-creds.json"
    cfg.write_text("{}")
    monkeypatch.setenv("GOOGLE_APPLICATION_CREDENTIALS", str(cfg))
    assert sheets.credentials_available() is True


def test_adc_path_that_does_not_exist_is_not_available(no_creds_env, monkeypatch, tmp_path):
    # 경로만 있고 파일이 없으면 호출 시점에 실패한다 — 미리 "없음"으로 판단해야 한다.
    monkeypatch.setenv("GOOGLE_APPLICATION_CREDENTIALS", str(tmp_path / "missing.json"))
    assert sheets.credentials_available() is False


def test_adc_path_uses_google_auth_default(no_creds_env, monkeypatch, tmp_path):
    cfg = tmp_path / "gha-creds.json"
    cfg.write_text("{}")
    monkeypatch.setenv("GOOGLE_APPLICATION_CREDENTIALS", str(cfg))

    calls = {}
    fake_creds = object()

    def fake_default(scopes=None):
        calls["scopes"] = scopes
        return fake_creds, "project-x"

    monkeypatch.setattr(sheets.google.auth, "default", fake_default)
    monkeypatch.setattr(sheets.gspread, "authorize", lambda c: ("client", c))

    assert sheets._get_client() == ("client", fake_creds)
    assert "https://www.googleapis.com/auth/spreadsheets" in calls["scopes"]


def test_json_env_wins_over_adc(no_creds_env, monkeypatch, tmp_path):
    """둘 다 있으면 명시적으로 넣은 서비스계정 JSON 을 쓴다(기존 동작 보존)."""
    cfg = tmp_path / "gha-creds.json"
    cfg.write_text("{}")
    monkeypatch.setenv("GOOGLE_APPLICATION_CREDENTIALS", str(cfg))
    monkeypatch.setenv("GOOGLE_CREDENTIALS_JSON", '{"type": "service_account"}')

    used = {}
    monkeypatch.setattr(
        sheets.Credentials, "from_service_account_info",
        lambda info, scopes: used.setdefault("info", info) or "sa-creds",
    )
    monkeypatch.setattr(sheets.google.auth, "default",
                        lambda scopes=None: pytest.fail("ADC 를 쓰면 안 된다"))
    monkeypatch.setattr(sheets.gspread, "authorize", lambda c: "client")

    assert sheets._get_client() == "client"
    assert used["info"] == {"type": "service_account"}
