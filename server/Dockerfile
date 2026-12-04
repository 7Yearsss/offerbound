# Built from the repository root so the question bank is available: docker build -f server/Dockerfile .
FROM eclipse-temurin:21-jdk AS build
WORKDIR /src
COPY server/pom.xml server/pom.xml
RUN apt-get update && apt-get install -y --no-install-recommends maven && rm -rf /var/lib/apt/lists/*
RUN cd server && mvn -q -B dependency:go-offline
COPY server server
COPY ios/Packages/OfferboundKit/Sources/OfferboundCore/Resources/content.json ios/Packages/OfferboundKit/Sources/OfferboundCore/Resources/content.json
RUN cd server && mvn -q -B package -DskipTests

FROM eclipse-temurin:21-jre
RUN useradd --system --uid 10001 app
USER app
WORKDIR /app
COPY --from=build /src/server/target/offerbound-server-*.jar app.jar
EXPOSE 8080
ENTRYPOINT ["java", "-XX:MaxRAMPercentage=75", "-jar", "/app/app.jar"]
