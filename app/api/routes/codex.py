import os
import shutil
import subprocess
from pathlib import Path

from fastapi import APIRouter, HTTPException
from pydantic import BaseModel

from app.core.codex_runtime import ensure_writable_codex_home

router = APIRouter()


class CodexRunRequest(BaseModel):
    query: str


class CodexRunResponse(BaseModel):
    stdout: str


@router.get("/codex/debug")
def codex_debug():
    codex_path = shutil.which("codex")
    codex_home = Path(ensure_writable_codex_home())
    
    debug_info = {
        "codex_path": codex_path,
        "codex_exists": os.path.exists("/usr/local/bin/codex") if codex_path else False,
        "codex_executable": os.access("/usr/local/bin/codex", os.X_OK) if os.path.exists("/usr/local/bin/codex") else False,
        "codex_home": str(codex_home),
        "codex_home_exists": codex_home.exists(),
        "env_vars": {
            "HOME": os.environ.get("HOME"),
            "CODEX_HOME": os.environ.get("CODEX_HOME"),
            "LAMBDA_TASK_ROOT": os.environ.get("LAMBDA_TASK_ROOT"),
        }
    }
    
    if codex_path and os.path.exists(codex_path):
        try:
            file_stat = os.stat(codex_path)
            debug_info["codex_stat"] = {
                "size": file_stat.st_size,
                "mode": oct(file_stat.st_mode),
            }
        except Exception as e:
            debug_info["stat_error"] = str(e)
    
    return debug_info


@router.get("/codex/version")
def codex_version():
    env = os.environ.copy()
    
    codex_home = Path(ensure_writable_codex_home())
    env["HOME"] = str(codex_home)
    
    
    codex_path = shutil.which("codex")
    
    try:
        out = subprocess.run(
            ["codex", "--version"],
            capture_output=True,
            text=True,
            env=env
        )
        
        return {
            "codex": out.stdout.strip() if out.returncode == 0 else None,
            "returncode": out.returncode,
            "stdout": out.stdout,
            "stderr": out.stderr,
            "codex_path": codex_path,
            "codex_home": str(codex_home)
        }
    except Exception as e:
        raise HTTPException(status_code=500, detail=f"Error running codex: {str(e)}")


@router.post("/codex/run", response_model=CodexRunResponse)
def codex_run(request: CodexRunRequest):
    command = [
        "codex",
        "exec",
        "--skip-git-repo-check",
        "--dangerously-bypass-approvals-and-sandbox",
        request.query,
    ]

    env = os.environ.copy()

    task_root = Path(os.environ.get("LAMBDA_TASK_ROOT", "/var/task"))

    codex_home = Path(ensure_writable_codex_home())
    env["HOME"] = str(codex_home)


    bundled_config = task_root / ".codex" / "config.toml"
    if bundled_config.exists():
        runtime_config_dir = codex_home / ".codex"
        runtime_config_dir.mkdir(parents=True, exist_ok=True)
        shutil.copy2(bundled_config, runtime_config_dir / "config.toml")

    try:
        completed = subprocess.run(
            command,
            check=True,
            capture_output=True,
            text=True,
            env=env,
            cwd=str(task_root),
        )
    except subprocess.CalledProcessError as exc:
        stdout = exc.stdout or ""
        stderr = exc.stderr or ""
        detail = stderr.strip() or stdout.strip() or "codex exec failed"
        raise HTTPException(status_code=500, detail=detail)

    return {"stdout": completed.stdout}

