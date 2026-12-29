"""Firebase ID token verification and role checks."""
from fastapi import Depends, HTTPException, Request
from fastapi.security import HTTPAuthorizationCredentials, HTTPBearer

bearer = HTTPBearer(auto_error=False)


class FirebaseIdentity:
    """Thin wrapper around Firebase Admin Auth (replaced by a fake in tests)."""

    def verify(self, token: str) -> dict:
        from firebase_admin import auth

        return auth.verify_id_token(token, check_revoked=True)

    def create_user(self, email: str, password: str, name: str) -> str:
        from firebase_admin import auth

        return auth.create_user(email=email, password=password, display_name=name).uid

    def set_disabled(self, uid: str, disabled: bool) -> None:
        from firebase_admin import auth

        auth.update_user(uid, disabled=disabled)
        if disabled:
            auth.revoke_refresh_tokens(uid)


def token_claims(request: Request,
                 creds: HTTPAuthorizationCredentials | None = Depends(bearer)) -> dict:
    if not creds:
        raise HTTPException(401, "Please log in")
    try:
        return request.app.state.identity.verify(creds.credentials)
    except Exception:
        raise HTTPException(401, "Your session is invalid. Please log in again")


def current_user(request: Request, claims: dict = Depends(token_claims)) -> dict:
    user = request.app.state.service.store.get("users", claims["uid"])
    if not user:
        raise HTTPException(403, "Profile not found")
    if user["role"] == "staff":
        staff = request.app.state.service.store.get("staff", user["userId"])
        if not staff or not staff["active"]:
            raise HTTPException(403, "This staff account is disabled")
    return user


def require(*roles: str):
    def check(user: dict = Depends(current_user)) -> dict:
        if user["role"] not in roles:
            raise HTTPException(403, "You do not have permission for this")
        return user

    return check
