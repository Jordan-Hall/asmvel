from rest_framework.pagination import PageNumberPagination


class ChirpPagination(PageNumberPagination):
    page_size = 50
