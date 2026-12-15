# Omech HRM SVC: .NET 8 API image. Built in GitHub Actions, loaded on the droplet (no build on the server).
FROM mcr.microsoft.com/dotnet/sdk:8.0 AS build
WORKDIR /src
COPY OmechHrm.Svc.csproj ./
RUN dotnet restore OmechHrm.Svc.csproj
COPY . ./
RUN dotnet publish OmechHrm.Svc.csproj -c Release -o /app/publish /p:UseAppHost=false

FROM mcr.microsoft.com/dotnet/aspnet:8.0 AS final
WORKDIR /app
ENV ASPNETCORE_URLS=http://+:8080
EXPOSE 8080
COPY --from=build /app/publish ./
USER app
ENTRYPOINT ["dotnet", "OmechHrm.Svc.dll"]
