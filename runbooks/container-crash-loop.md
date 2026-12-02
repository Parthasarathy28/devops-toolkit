# Runbook: container keeps restarting

**Symptoms:** `docker ps` shows `Restarting (1) 5 seconds ago`, or uptime keeps resetting.

## 1. Read why it died

```bash
docker ps -a --filter name=<name>
docker inspect -f 'exit={{.State.ExitCode}} oom={{.State.OOMKilled}} restarts={{.RestartCount}}' <name>
docker logs --tail 100 <name>
```

| Exit code | Meaning | Usual cause |
|---|---|---|
| 137 + `oom=true` | Killed for memory | Memory limit too low, or a leak. Check `docker stats`. |
| 137, `oom=false` | SIGKILL from outside | Healthcheck failing, or an orchestrator killed it |
| 1 | App error | Read the logs: missing env var, bad config, DB unreachable |
| 127 | Command not found | Wrong entrypoint, or a missing binary in the image |

## 2. Common traps

- **Recreated without its overrides.** A CI job ran `docker compose up` with only the
  base file, dropping `docker-compose.override.yml` env vars. Compare
  `docker inspect` env with what the app expects.
- **Pulled `:latest` instead of the running tag.** Always recreate with the tag that
  was running: `IMAGE_TAG=build-123 docker compose up -d`.
- **Depends on a DB that is not ready yet.** Use `depends_on: condition: service_healthy`.
- **Bind-mounted config changed but container not recreated.** Use
  `docker compose up -d --force-recreate <service>`.

## 3. Stop the noise while you debug

```bash
docker update --restart=no <name>   # stop the loop, keep the container to inspect
```

Remember to restore the restart policy afterwards.
