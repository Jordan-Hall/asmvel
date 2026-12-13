from rest_framework.generics import ListAPIView, RetrieveAPIView

from .models import Chirp
from .pagination import ChirpPagination
from .serializers import ChirpSerializer


class ChirpList(ListAPIView):
    queryset = Chirp.objects.select_related("author").order_by("-id")
    serializer_class = ChirpSerializer
    pagination_class = ChirpPagination


class ChirpDetail(RetrieveAPIView):
    queryset = Chirp.objects.select_related("author")
    serializer_class = ChirpSerializer
