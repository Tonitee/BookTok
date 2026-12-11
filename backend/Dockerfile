# Imagem da API BookTok. Compila no processador da máquina que faz o build
# (BUILDPLATFORM) e gera a imagem para o alvo (TARGETARCH), por exemplo linux/arm64
# para a VM Ampere da Oracle, sem emulação na etapa de compilação.
FROM --platform=$BUILDPLATFORM mcr.microsoft.com/dotnet/sdk:10.0 AS build
ARG TARGETARCH
WORKDIR /src
COPY src/BookTok.Api/BookTok.Api.csproj src/BookTok.Api/
RUN dotnet restore src/BookTok.Api/BookTok.Api.csproj -a $TARGETARCH
COPY src/ src/
RUN dotnet publish src/BookTok.Api/BookTok.Api.csproj -c Release -a $TARGETARCH --no-restore -o /app

FROM mcr.microsoft.com/dotnet/aspnet:10.0
WORKDIR /app
COPY --from=build /app .
ENV ASPNETCORE_HTTP_PORTS=8080 \
    DOTNET_gcServer=0
EXPOSE 8080
# Usuário sem privilégios que já vem na imagem oficial.
USER $APP_UID
ENTRYPOINT ["dotnet", "BookTok.Api.dll"]
