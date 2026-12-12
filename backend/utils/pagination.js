function hasPaginationParams(query = {}) {
  if (!query || typeof query !== "object") return false;
  return (
    (query.page !== undefined && query.page !== "") ||
    (query.limit !== undefined && query.limit !== "")
  );
}

function parsePagination(query = {}, { defaultLimit = 20, maxLimit = 100 } = {}) {
  const parsedPage = Number.parseInt(query.page, 10);
  const page = Number.isFinite(parsedPage) && parsedPage > 0 ? parsedPage : 1;

  const parsedLimit = Number.parseInt(query.limit, 10);
  const limit =
    Number.isFinite(parsedLimit) && parsedLimit > 0
      ? Math.min(parsedLimit, maxLimit)
      : defaultLimit;

  const skip = (page - 1) * limit;
  return { page, limit, skip };
}

async function paginateQuery(
  Model,
  filter = {},
  buildQuery = (q) => q,
  queryParams = {},
  options = {}
) {
  if (options.optional && !hasPaginationParams(queryParams)) {
    const rawItems = await buildQuery(Model.find(filter));
    const items = Array.isArray(rawItems) ? rawItems : [];
    return {
      items,
      pagination: {
        page: 1,
        limit: items.length || parsePagination(queryParams, options).limit,
        total: items.length,
        totalPages: 1,
      },
    };
  }

  const { page, limit, skip } = parsePagination(queryParams, options);
  const query = buildQuery(Model.find(filter));
  const supportsDbPaging =
    query &&
    typeof query.skip === "function" &&
    typeof query.limit === "function";

  let pagedQuery = query;
  if (supportsDbPaging) {
    if (typeof query.sort === "function" && !Object.hasOwn(query.options?.sort ?? {}, "_id")) {
      pagedQuery = pagedQuery.sort({ _id: 1 });
    }
    pagedQuery = pagedQuery.skip(skip).limit(limit);
  }

  const [rawItems, countedTotal] = await Promise.all([
    pagedQuery,
    supportsDbPaging && typeof Model.countDocuments === "function"
      ? Model.countDocuments(query.getFilter?.() ?? filter)
      : Promise.resolve(null),
  ]);

  const items = Array.isArray(rawItems) ? rawItems : [];
  const total =
    supportsDbPaging && typeof countedTotal === "number"
      ? countedTotal
      : items.length;
  const pagedItems = supportsDbPaging ? items : items.slice(skip, skip + limit);
  const totalPages = Math.max(Math.ceil(total / limit), 1);

  return {
    items: pagedItems,
    pagination: {
      page,
      limit,
      total,
      totalPages,
    },
  };
}

function paginateArray(items = [], queryParams = {}, options = {}) {
  const { page, limit, skip } = parsePagination(queryParams, options);
  const total = items.length;
  const totalPages = Math.max(Math.ceil(total / limit), 1);
  return {
    items: items.slice(skip, skip + limit),
    pagination: {
      page,
      limit,
      total,
      totalPages,
    },
  };
}

module.exports = {
  hasPaginationParams,
  parsePagination,
  paginateQuery,
  paginateArray,
};
