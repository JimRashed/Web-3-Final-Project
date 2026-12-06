FROM quay.io/keycloak/keycloak:26.7.5

COPY --chown=1000:0 quizarena-realm.json /opt/keycloak/data/import/quizarena-realm.json

CMD ["start", "--import-realm"]
