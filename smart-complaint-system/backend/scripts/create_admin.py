"""Create the first administrator (or promote an existing Firebase account).

Usage (from the backend folder): python -m scripts.create_admin admin@college.edu "Admin Name"
"""
import getpass
import sys

from dotenv import load_dotenv
from firebase_admin import auth

from app.main import init_firebase
from app.store import FirestoreStore


def main():
    if len(sys.argv) != 3:
        sys.exit(__doc__)
    email, name = sys.argv[1], sys.argv[2]
    load_dotenv()
    init_firebase()
    try:
        uid = auth.get_user_by_email(email).uid
        print("Existing account found; it will become an admin.")
    except auth.UserNotFoundError:
        password = getpass.getpass("New password (min 8 characters): ")
        if len(password) < 8:
            sys.exit("Password too short")
        uid = auth.create_user(email=email, password=password, display_name=name).uid
    store = FirestoreStore()
    store.set("users", uid, {"userId": uid, "name": name, "email": email,
                             "role": "admin", "department": "Administration",
                             "createdAt": ""})
    print("Admin ready:", email)


if __name__ == "__main__":
    main()
