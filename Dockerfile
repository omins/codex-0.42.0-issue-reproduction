FROM public.ecr.aws/lambda/python:3.12

ENV HOME=${LAMBDA_TASK_ROOT}

# Python deps
COPY requirements.txt ${LAMBDA_TASK_ROOT}
RUN python -m pip install --upgrade pip && pip install -r requirements.txt

ARG TARGETARCH
RUN dnf -y install tar gzip && dnf clean all && rm -rf /var/cache/dnf

ARG CODEX_TAG=0.42.0

RUN ARCH_TGZ=$(case "$TARGETARCH" in \
      amd64) echo "codex-x86_64-unknown-linux-musl.tar.gz" ;; \
      arm64) echo "codex-aarch64-unknown-linux-musl.tar.gz" ;; \
      *) echo "unsupported-$TARGETARCH"; exit 1 ;; \
    esac) \
 && curl -L "https://github.com/openai/codex/releases/download/rust-v${CODEX_TAG}/${ARCH_TGZ}" -o /tmp/codex.tgz \
 && tar -xzf /tmp/codex.tgz -C /usr/local/bin \
 && mv /usr/local/bin/codex-* /usr/local/bin/codex \
 && chmod +x /usr/local/bin/codex \
 && rm -f /tmp/codex.tgz


# Configure Codex client at build time
RUN mkdir -p "$LAMBDA_TASK_ROOT/.codex" && \
    cat > "$LAMBDA_TASK_ROOT/.codex/config.toml" <<EOF

model = "gpt-5-codex"
model_provider = "openai"

[model_providers.openai]
name = "OpenAI"
base_url = "https://api.openai.com/v1"
env_key = "OPENAI_API_KEY"
wire_api = "responses"
model_reasoning_effort = "low"
model_reasoning_summary = "concise"
sandbox_mode = "danger-full-access"

EOF



# your app
COPY app ${LAMBDA_TASK_ROOT}/app

CMD ["app.main.handler"]
