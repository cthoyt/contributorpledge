.PHONY: publish-prod

publish-prod:
	rsync -PvrthlO --delete --info=progress2 --exclude .git ./ yavin:/srv/www/org.stewardshiplab.contributorpledge
