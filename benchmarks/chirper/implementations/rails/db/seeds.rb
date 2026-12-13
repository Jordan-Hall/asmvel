timestamp = Time.utc(2026, 1, 1)
timestamps = { created_at: timestamp, updated_at: timestamp }

ApplicationRecord.transaction do
  Author.upsert_all((1..10).map do |id|
    { id: id, username: "author#{id}", **timestamps }
  end)

  Chirp.upsert_all((1..200).map do |id|
    { id: id, text: "Chirp #{id}", author_id: ((id - 1) % 10) + 1, **timestamps }
  end)
end
