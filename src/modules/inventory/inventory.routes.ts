import { Router } from "express";
import { z } from "zod";
import { authenticate, currentUser, requireRole } from "../../middleware/auth.js";
import { parse } from "../../middleware/validate.js";
import { listInventory, listMovements, restock } from "./inventory.service.js";

export const inventoryRouter = Router();

inventoryRouter.use(authenticate, requireRole("ADMIN"));

const restockSchema = z.object({ quantity: z.number().int().positive().max(1_000_000) });

inventoryRouter.get("/", async (_req, res) => {
  res.json(await listInventory());
});

inventoryRouter.post("/:productId/restock", async (req, res) => {
  const { quantity } = parse(restockSchema, req.body);
  res.json(await restock(req.params.productId as string, quantity, currentUser(req).id));
});

inventoryRouter.get("/:productId/movements", async (req, res) => {
  res.json(await listMovements(req.params.productId as string));
});
