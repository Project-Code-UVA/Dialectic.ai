from functools import lru_cache

from pydantic_settings import BaseSettings, SettingsConfigDict


class Settings(BaseSettings):
    """Values come from the environment or api/.env. See api/.env.example."""

    model_config = SettingsConfigDict(env_file=".env", extra="ignore")

    # Comma-separated browser origins allowed to call the API, e.g. the Vercel URL.
    cors_origins: str = "http://localhost:3000"

    database_url: str | None = None
    supabase_url: str | None = None

    aws_region: str = "us-east-1"
    aws_bearer_token_bedrock: str | None = None
    gemini_api_key: str | None = None
    # PydanticAI model strings, e.g. "bedrock:<model-id>" or "google-gla:<model-name>".
    claim_model: str | None = None
    analysis_model: str | None = None

    assemblyai_api_key: str | None = None
    exa_api_key: str | None = None


@lru_cache
def get_settings() -> Settings:
    return Settings()
