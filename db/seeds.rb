PledgeVersion.transaction do
  Rails.root.glob("pledges/*.md").each do |path|
    number = path.basename(".md").to_s
    text = path.read(encoding: "UTF-8")
    version = PledgeVersion.find_or_create_by!(number: number) { |row| row.text = text }
    raise "Published pledge #{number} has changed. Save the revision under a new version." unless version.text == text
  end
end
