from django.urls import path

from .views import ChirpDetail, ChirpList

urlpatterns = [
    path("chirps", ChirpList.as_view(), name="chirp-list"),
    path("chirps/<int:pk>", ChirpDetail.as_view(), name="chirp-detail"),
]
