# cautious-funicular

TypeScript REST API for an e-commerce application: **products**, **users** (roles `CUSTOMER` / `ADMIN`), **inventory**, and **purchases**.

Stack: Node.js 20+, Express 5, Prisma 7 (SQLite), Zod, JWT auth, Vitest + Supertest.

## Getting started

```bash
npm install                 # also generates the Prisma client
cp .env.example .env        # then set a real JWT_SECRET
npm run db:migrate          # create the SQLite database
npm run db:seed             # admin@example.com / admin12345 + sample products
npm run dev                 # http://localhost:3000
```

Other scripts: `npm test`, `npm run typecheck`, `npm run build && npm start`.

## Roles

- Anyone can register; new accounts are always `CUSTOMER`.
- An `ADMIN` can promote other users (`PATCH /users/:id/role`). The seed creates the first admin.
- **Customers** purchase products. **Admins** manage products and restock inventory.

## API

Authenticated routes need `Authorization: Bearer <token>` (from register/login).
Errors use the format `{ "error": { "code": "...", "message": "..." } }`.

| Method | Path | Access | Description |
|---|---|---|---|
| GET | `/health` | public | Health check |
| POST | `/auth/register` | public | `{ name, email, password }` → `{ user, token }` |
| POST | `/auth/login` | public | `{ email, password }` → `{ user, token }` |
| GET | `/users/me` | any user | Current user |
| GET | `/users` | admin | List users |
| PATCH | `/users/:id/role` | admin | `{ role: "CUSTOMER" \| "ADMIN" }` |
| GET | `/products` | public | List products with `quantityAvailable` |
| GET | `/products/:id` | public | One product |
| POST | `/products` | admin | `{ name, description }` (starts with 0 stock) |
| PATCH | `/products/:id` | admin | Update name / description |
| DELETE | `/products/:id` | admin | Delete product |
| GET | `/inventory` | admin | Stock for all products |
| POST | `/inventory/:productId/restock` | admin | `{ quantity }` adds stock |
| GET | `/inventory/:productId/movements` | admin | Stock change history |
| POST | `/purchases` | customer | `{ productId, quantity }` buys and reduces stock |
| GET | `/purchases/me` | customer | Own purchase history |
| GET | `/purchases` | admin | All purchases |

## Design notes

- **No overselling:** a purchase runs in a transaction that decrements stock only
  `WHERE quantity >= requested`. If no row changes, it returns `409 INSUFFICIENT_STOCK`.
- **Audit log:** every purchase and restock writes a `StockMovement` row.
- Roles are read from the database on every request, so a role change takes effect immediately.
- To switch to PostgreSQL, change the datasource provider in `prisma/schema.prisma` and swap the
  driver adapter in `src/lib/prisma.ts` for `@prisma/adapter-pg`.

## Layout

```
src/
  app.ts, server.ts, config.ts
  lib/          prisma client, JWT, error types
  middleware/   authenticate / requireRole, validation, error handler
  modules/      auth, users, products, inventory, purchases (routes + service each)
prisma/         schema, migrations, seed
tests/          integration tests
```
