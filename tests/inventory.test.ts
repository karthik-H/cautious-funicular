import { beforeEach, describe, expect, it } from "vitest";
import { prisma } from "../src/lib/prisma.js";
import { api, bearer, createProduct, createUser, resetDb } from "./helpers.js";

beforeEach(resetDb);

describe("inventory", () => {
  it("lets admins restock and records a movement", async () => {
    const admin = await createUser("ADMIN");
    const product = await createProduct(2);

    const res = await api()
      .post(`/inventory/${product.id}/restock`)
      .set(bearer(admin.token))
      .send({ quantity: 10 });

    expect(res.status).toBe(200);
    expect(res.body.quantity).toBe(12);

    const movements = await api().get(`/inventory/${product.id}/movements`).set(bearer(admin.token));
    expect(movements.body).toEqual([expect.objectContaining({ change: 10, type: "RESTOCK", userId: admin.user.id })]);
  });

  it("forbids customers from restocking or viewing inventory", async () => {
    const customer = await createUser("CUSTOMER");
    const product = await createProduct();

    expect((await api().post(`/inventory/${product.id}/restock`).set(bearer(customer.token)).send({ quantity: 1 })).status).toBe(403);
    expect((await api().get("/inventory").set(bearer(customer.token))).status).toBe(403);
  });

  it("rejects non-positive or non-integer quantities and unknown products", async () => {
    const admin = await createUser("ADMIN");
    const product = await createProduct();

    for (const quantity of [0, -5, 1.5, "3"]) {
      const res = await api().post(`/inventory/${product.id}/restock`).set(bearer(admin.token)).send({ quantity });
      expect(res.status).toBe(400);
    }
    const missing = await api().post("/inventory/nope/restock").set(bearer(admin.token)).send({ quantity: 1 });
    expect(missing.status).toBe(404);
  });

  it("applies concurrent restocks without losing updates", async () => {
    const admin = await createUser("ADMIN");
    const product = await createProduct();

    await Promise.all(
      Array.from({ length: 10 }, () =>
        api().post(`/inventory/${product.id}/restock`).set(bearer(admin.token)).send({ quantity: 3 }),
      ),
    );

    const inventory = await prisma.inventory.findUniqueOrThrow({ where: { productId: product.id } });
    expect(inventory.quantity).toBe(30);
  });
});
