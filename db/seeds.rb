PledgeVersion.transaction do
  Rails.root.glob("pledges/*.md").each do |path|
    number = path.basename(".md").to_s
    text = path.read(encoding: "UTF-8")
    version = PledgeVersion.find_or_create_by!(number: number) { |row| row.text = text }
    next if version.text == text

    if version.signatures.exists? && ENV["FORCE"] != "1"
      raise "Signed pledge #{number} has changed. Save the revision under a new version, or set FORCE=1."
    end
    PledgeVersion.where(id: version.id).update_all(text: text)
  end
end
