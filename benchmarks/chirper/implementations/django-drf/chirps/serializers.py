from rest_framework import serializers

from .models import Author, Chirp


class AuthorSerializer(serializers.ModelSerializer):
    class Meta:
        model = Author
        fields = ("id", "username", "created_at", "updated_at")


class ChirpSerializer(serializers.ModelSerializer):
    author = AuthorSerializer(read_only=True)

    class Meta:
        model = Chirp
        fields = ("id", "text", "author_id", "created_at", "updated_at", "author")
