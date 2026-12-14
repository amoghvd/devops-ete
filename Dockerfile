FROM node:22-alpine
WORKDIR /app
COPY package.json ./
RUN npm install --omit=dev
COPY app.js ./
ARG VERSION=local
ENV VERSION=$VERSION
USER node
EXPOSE 3000
CMD ["node","app.js"]
