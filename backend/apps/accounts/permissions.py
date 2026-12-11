from rest_framework.permissions import BasePermission


class HasBusinessRole(BasePermission):
    role = None

    def has_permission(self, request, view):
        user = request.user
        valid = bool(
            user
            and user.is_authenticated
            and getattr(getattr(user, "profile", None), "role", None) == self.role
        )
        if valid and self.role == "client":
            return not user.is_staff and not user.is_superuser
        return valid


class IsClientRole(HasBusinessRole):
    role = "client"


class IsAdminRole(HasBusinessRole):
    role = "admin"


class IsApplicationUser(BasePermission):
    def has_permission(self, request, view):
        user = request.user
        valid = bool(
            user
            and user.is_authenticated
            and getattr(getattr(user, "profile", None), "role", None)
            in {"client", "admin"}
        )
        if valid and user.profile.role == "client":
            return not user.is_staff and not user.is_superuser
        return valid
