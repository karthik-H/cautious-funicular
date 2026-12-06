import { beforeEach, describe, expect, it } from "vitest";
import { prisma } from "../src/lib/prisma.js";
import { api, bearer, createProduct, createUser, resetDb } from "./helpers.js";

beforeEach(resetDb);

describe("purchases", () => {
  it("lets a customer buy and reduces the stock", async () => {
    const customer = await createUser("CUSTOMER");
    const product = await createProduct(5);

    const res = await api()
      .post("/purchases")
      .set(bearer(customer.token))
      .send({ productId: product.id, quantity: 2 });

    expect(res.status).toBe(201);
    expect(res.body).toMatchObject({ productId: product.id, userId: customer.user.id, quantity: 2 });
    expect((await api().get(`/products/${product.id}`)).body.quantityAvailable).toBe(3);

    const history = await api().get("/purchases/me").set(bearer(customer.token));
    expect(history.body).toHaveLength(1);
  });

  it("rejects a purchase larger than the available stock and leaves stock unchanged", async () => {
    const customer = await createUser("CUSTOMER");
    const product = await createProduct(1);

    const res = await api()
      .post("/purchases")
      .set(bearer(customer.token))
      .send({ productId: product.id, quantity: 2 });

    expect(res.status).toBe(409);
    expect(res.body.error.code).toBe("INSUFFICIENT_STOCK");
    expect((await api().get(`/products/${product.id}`)).body.quantityAvailable).toBe(1);
    expect(await prisma.purchase.count()).toBe(0);
  });

  it("returns 404 for unknown products and 400 for bad quantities", async () => {
    const customer = await createUser("CUSTOMER");
    const product = await createProduct(5);

    expect((await api().post("/purchases").set(bearer(customer.token)).send({ productId: "nope", quantity: 1 })).status).toBe(404);
    expect((await api().post("/purchases").set(bearer(customer.token)).send({ productId: product.id, quantity: 0 })).status).toBe(400);
  });

  it("forbids admins from purchasing and customers from listing all purchases", async () => {
    const admin = await createUser("ADMIN");
    const customer = await createUser("CUSTOMER");
    const product = await createProduct(5);

    expect((await api().post("/purchases").set(bearer(admin.token)).send({ productId: product.id, quantity: 1 })).status).toBe(403);
    expect((await api().get("/purchases").set(bearer(customer.token))).status).toBe(403);
    expect((await api().get("/purchases").set(bearer(admin.token))).status).toBe(200);
  });

  it("never oversells when many customers buy at the same time", async () => {
    const product = await createProduct(5);
    const customers = await Promise.all(Array.from({ length: 12 }, () => createUser("CUSTOMER")));

    const results = await Promise.all(
      customers.map((c) =>
        api().post("/purchases").set(bearer(c.token)).send({ productId: product.id, quantity: 1 }),
      ),
    );

    expect(results.filter((r) => r.status === 201)).toHaveLength(5);
    expect(results.filter((r) => r.status === 409)).toHaveLength(7);

    const inventory = await prisma.inventory.findUniqueOrThrow({ where: { productId: product.id } });
    expect(inventory.quantity).toBe(0);
    expect(await prisma.purchase.count()).toBe(5);
  });

  it("restocked items can be purchased again", async () => {
    const admin = await createUser("ADMIN");
    const customer = await createUser("CUSTOMER");
    const product = await createProduct(0);

    await api().post(`/inventory/${product.id}/restock`).set(bearer(admin.token)).send({ quantity: 4 });
    const res = await api().post("/purchases").set(bearer(customer.token)).send({ productId: product.id, quantity: 4 });
    expect(res.status).toBe(201);

    const movements = await prisma.stockMovement.findMany({ where: { productId: product.id }, orderBy: { createdAt: "asc" } });
    expect(movements.map((m) => [m.type, m.change])).toEqual([["RESTOCK", 4], ["PURCHASE", -4]]);
  });
});
