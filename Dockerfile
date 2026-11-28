FROM ruby:4.0.10-alpine AS builder
WORKDIR /app
RUN apk add --no-cache build-base postgresql-dev yaml-dev
ARG BUNDLE_WITHOUT=development:test
ENV BUNDLE_WITHOUT=$BUNDLE_WITHOUT BUNDLE_FROZEN=true
COPY .ruby-version Gemfile Gemfile.lock ./
RUN bundle install

FROM ruby:4.0.10-alpine
RUN apk add --no-cache libpq tzdata yaml && adduser -D pledge
WORKDIR /app
ARG BUNDLE_WITHOUT=development:test
ENV RAILS_ENV=production BUNDLE_WITHOUT=$BUNDLE_WITHOUT BUNDLE_FROZEN=true PORT=5000
COPY --from=builder /usr/local/bundle /usr/local/bundle
COPY --chown=pledge:pledge . .
RUN SECRET_KEY_BASE_DUMMY=1 APP_HOST=localhost MAIL_FROM=build@localhost SMTP_ADDRESS=localhost bundle exec rake assets:precompile
RUN mkdir -p log tmp && chown pledge:pledge log tmp
USER pledge
EXPOSE 5000
CMD ["bundle", "exec", "puma", "-C", "config/puma.rb"]
