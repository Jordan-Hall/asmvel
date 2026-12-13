from datetime import datetime, timezone

from django.db import migrations


def seed(apps, schema_editor):
    Author = apps.get_model("chirps", "Author")
    Chirp = apps.get_model("chirps", "Chirp")
    alias = schema_editor.connection.alias
    timestamp = datetime(2026, 1, 1, tzinfo=timezone.utc)

    Author.objects.using(alias).bulk_create([
        Author(id=id, username=f"author{id}") for id in range(1, 11)
    ])
    Chirp.objects.using(alias).bulk_create([
        Chirp(id=id, text=f"Chirp {id}", author_id=((id - 1) % 10) + 1)
        for id in range(1, 201)
    ])
    # auto_now/auto_now_add run on insert, so set the shared fixture time afterward.
    Author.objects.using(alias).filter(id__range=(1, 10)).update(
        created_at=timestamp, updated_at=timestamp,
    )
    Chirp.objects.using(alias).filter(id__range=(1, 200)).update(
        created_at=timestamp, updated_at=timestamp,
    )


def unseed(apps, schema_editor):
    alias = schema_editor.connection.alias
    apps.get_model("chirps", "Chirp").objects.using(alias).filter(id__range=(1, 200)).delete()
    apps.get_model("chirps", "Author").objects.using(alias).filter(id__range=(1, 10)).delete()


class Migration(migrations.Migration):
    dependencies = [("chirps", "0001_initial")]
    operations = [migrations.RunPython(seed, unseed)]
