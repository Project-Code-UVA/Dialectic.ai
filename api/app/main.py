from fastapi import FastAPI

app = FastAPI(title="Dialectic.ai API")


@app.get("/health")
def health() -> dict[str, str]:
    return {"status": "ok"}
